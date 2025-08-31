package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"time"

	mqtt "github.com/eclipse/paho.mqtt.golang"
	"github.com/segmentio/kafka-go"
)

type TelemetryData struct {
	VehicleID string    `json:"vehicle_id"`
	Timestamp time.Time `json:"timestamp"`
	Location  Location  `json:"location"`
	Speed     float64   `json:"speed"`
	Battery   float64   `json:"battery"`
}

type Location struct {
	Lat float64 `json:"lat"`
	Lon float64 `json:"lon"`
}

type Service struct {
	mqttClient mqtt.Client
	kafkaWriter *kafka.Writer
	logger     *slog.Logger
}

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	
	mqttBroker := getEnv("MQTT_BROKER", "tcp://mosquitto:1883")
	kafkaBroker := getEnv("KAFKA_BROKER", "redpanda:9092")
	mqttTopic := getEnv("MQTT_TOPIC", "vehicle/telemetry")
	kafkaTopic := getEnv("KAFKA_TOPIC", "telemetry")

	svc := &Service{
		logger: logger,
		kafkaWriter: &kafka.Writer{
			Addr:         kafka.TCP(kafkaBroker),
			Topic:        kafkaTopic,
			Balancer:     &kafka.LeastBytes{},
			RequiredAcks: kafka.RequireOne,
			Async:        false,
		},
	}

	// MQTT client setup
	opts := mqtt.NewClientOptions().AddBroker(mqttBroker).SetClientID("telemetry-ingest")
	opts.SetDefaultPublishHandler(svc.mqttMessageHandler)
	opts.SetOnConnectHandler(func(client mqtt.Client) {
		logger.Info("Connected to MQTT broker", "broker", mqttBroker)
		if token := client.Subscribe(mqttTopic, 0, svc.mqttMessageHandler); token.Wait() && token.Error() != nil {
			logger.Error("Failed to subscribe to MQTT topic", "error", token.Error())
		}
	})

	svc.mqttClient = mqtt.NewClient(opts)
	if token := svc.mqttClient.Connect(); token.Wait() && token.Error() != nil {
		logger.Error("Failed to connect to MQTT", "error", token.Error())
		os.Exit(1)
	}

	// Health check server
	http.HandleFunc("/healthz", svc.healthHandler)
	http.HandleFunc("/readyz", svc.readyHandler)

	go func() {
		logger.Info("Starting health server on :8080")
		if err := http.ListenAndServe(":8080", nil); err != nil {
			logger.Error("Health server failed", "error", err)
		}
	}()

	// Wait for shutdown signal
	c := make(chan os.Signal, 1)
	signal.Notify(c, os.Interrupt)
	<-c

	logger.Info("Shutting down...")
	svc.mqttClient.Disconnect(250)
	svc.kafkaWriter.Close()
}

func (s *Service) mqttMessageHandler(client mqtt.Client, msg mqtt.Message) {
	var telemetry TelemetryData
	if err := json.Unmarshal(msg.Payload(), &telemetry); err != nil {
		s.logger.Error("Failed to unmarshal MQTT message", "error", err)
		return
	}

	// Forward to Kafka
	kafkaMsg := kafka.Message{
		Key:   []byte(telemetry.VehicleID),
		Value: msg.Payload(),
		Time:  time.Now(),
	}

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	if err := s.kafkaWriter.WriteMessages(ctx, kafkaMsg); err != nil {
		s.logger.Error("Failed to write to Kafka", "error", err)
		return
	}

	s.logger.Info("Forwarded telemetry", 
		"vehicle_id", telemetry.VehicleID, 
		"topic", s.kafkaWriter.Topic)
}

func (s *Service) healthHandler(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
	fmt.Fprintln(w, "OK")
}

func (s *Service) readyHandler(w http.ResponseWriter, r *http.Request) {
	if s.mqttClient.IsConnected() {
		w.WriteHeader(http.StatusOK)
		fmt.Fprintln(w, "Ready")
	} else {
		w.WriteHeader(http.StatusServiceUnavailable)
		fmt.Fprintln(w, "Not Ready")
	}
}

func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}