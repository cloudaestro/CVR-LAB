FROM golang:1.21-alpine AS builder

WORKDIR /app
COPY go.mod go.sum ./
RUN go mod download

COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -a -installsuffix cgo -o trip-api .

FROM gcr.io/distroless/static-debian12:nonroot

COPY --from=builder /app/trip-api /trip-api

USER 65532:65532

EXPOSE 8080

ENTRYPOINT ["/trip-api"]