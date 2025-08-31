package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"time"

	"github.com/segmentio/kafka-go"
)

type TripAPI struct {
	kafkaReader *kafka.Reader
	trips       []Trip
	logger      *slog.Logger
}

type Trip struct {
	ID        string    `json:"id"`
	VehicleID string    `json:"vehicle_id"`
	StartTime time.Time `json:"start_time"`
	EndTime   time.Time `json:"end_time"`
	Distance  float64   `json:"distance_km"`
	AvgSpeed  float64   `json:"avg_speed_kmh"`
	Status    string    `json:"status"`
}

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

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	
	kafkaBroker := getEnv("KAFKA_BROKER", "redpanda:9092")
	kafkaTopic := getEnv("KAFKA_TOPIC", "telemetry")
	port := getEnv("PORT", "8080")

	api := &TripAPI{
		logger: logger,
		trips:  []Trip{},
		kafkaReader: kafka.NewReader(kafka.ReaderConfig{
			Brokers: []string{kafkaBroker},
			Topic:   kafkaTopic,
			GroupID: "trip-api",
		}),
	}

	// Start consuming telemetry data
	go api.consumeTelemetry()

	// HTTP routes
	http.HandleFunc("/trips", api.tripsHandler)
	http.HandleFunc("/trips/", api.tripHandler)
	http.HandleFunc("/healthz", api.healthHandler)
	http.HandleFunc("/readyz", api.readyHandler)
	http.HandleFunc("/metrics", api.metricsHandler)

	// Start server
	server := &http.Server{
		Addr:    ":" + port,
		Handler: http.DefaultServeMux,
	}

	go func() {
		logger.Info("Starting trip-api server", "port", port)
		if err := server.ListenAndServe(); err != http.ErrServerClosed {
			logger.Error("Server failed", "error", err)
		}
	}()

	// Wait for shutdown signal
	c := make(chan os.Signal, 1)
	signal.Notify(c, os.Interrupt)
	<-c

	logger.Info("Shutting down...")
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	api.kafkaReader.Close()
	server.Shutdown(ctx)
}

func (api *TripAPI) consumeTelemetry() {
	for {
		msg, err := api.kafkaReader.ReadMessage(context.Background())
		if err != nil {
			api.logger.Error("Failed to read from Kafka", "error", err)
			time.Sleep(time.Second)
			continue
		}

		var telemetry TelemetryData
		if err := json.Unmarshal(msg.Value, &telemetry); err != nil {
			api.logger.Error("Failed to unmarshal telemetry", "error", err)
			continue
		}

		api.logger.Info("Processed telemetry", "vehicle_id", telemetry.VehicleID)
		
		// Simulate trip aggregation logic
		api.updateTrip(telemetry)
	}
}

func (api *TripAPI) updateTrip(telemetry TelemetryData) {
	// Simple logic: create new trip if none exists for vehicle
	found := false
	for i := range api.trips {
		if api.trips[i].VehicleID == telemetry.VehicleID && api.trips[i].Status == "active" {
			// Update existing trip
			api.trips[i].EndTime = telemetry.Timestamp
			api.trips[i].AvgSpeed = (api.trips[i].AvgSpeed + telemetry.Speed) / 2
			found = true
			break
		}
	}

	if !found {
		// Create new trip
		trip := Trip{
			ID:        fmt.Sprintf("trip-%s-%d", telemetry.VehicleID, len(api.trips)+1),
			VehicleID: telemetry.VehicleID,
			StartTime: telemetry.Timestamp,
			EndTime:   telemetry.Timestamp,
			Distance:  0.0,
			AvgSpeed:  telemetry.Speed,
			Status:    "active",
		}
		api.trips = append(api.trips, trip)
	}
}

func (api *TripAPI) tripsHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	
	// Simulate some processing time for canary testing
	if delay := r.URL.Query().Get("delay"); delay != "" {
		if d, err := strconv.Atoi(delay); err == nil {
			time.Sleep(time.Duration(d) * time.Millisecond)
		}
	}
	
	// Simulate error rate for canary testing
	if r.URL.Query().Get("error") == "true" {
		w.WriteHeader(http.StatusInternalServerError)
		json.NewEncoder(w).Encode(map[string]string{"error": "simulated error"})
		return
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"trips": api.trips,
		"count": len(api.trips),
	})
}

func (api *TripAPI) tripHandler(w http.ResponseWriter, r *http.Request) {
	tripID := r.URL.Path[7:] // Remove "/trips/"
	
	for _, trip := range api.trips {
		if trip.ID == tripID {
			w.Header().Set("Content-Type", "application/json")
			json.NewEncoder(w).Encode(trip)
			return
		}
	}
	
	w.WriteHeader(http.StatusNotFound)
	json.NewEncoder(w).Encode(map[string]string{"error": "trip not found"})
}

func (api *TripAPI) healthHandler(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
	fmt.Fprintln(w, "OK")
}

func (api *TripAPI) readyHandler(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
	fmt.Fprintln(w, "Ready")
}

func (api *TripAPI) metricsHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "text/plain")
	fmt.Fprintf(w, "# HELP trip_api_trips_total Total number of trips\n")
	fmt.Fprintf(w, "# TYPE trip_api_trips_total counter\n")
	fmt.Fprintf(w, "trip_api_trips_total %d\n", len(api.trips))
}

func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}