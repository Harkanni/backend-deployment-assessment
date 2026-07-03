# ── Build stage ───────────────────────────────────────────────────────────────
FROM golang:1.25-alpine AS builder

WORKDIR /app

# Copy go module files from the Go project subdirectory
COPY Server/MuchToDo/go.mod Server/MuchToDo/go.sum ./
RUN go mod download

# Copy the full Go source
COPY Server/MuchToDo/ .

# Build the binary
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /app/server ./cmd/api/main.go

# ── Run stage ─────────────────────────────────────────────────────────────────
FROM alpine:3.20

WORKDIR /app

# Add non-root user
RUN addgroup -S appgroup && adduser -S appuser -G appgroup

# ca-certificates needed for TLS connections
RUN apk --no-cache add ca-certificates tzdata curl

COPY --from=builder /app/server .

# Set ownership to non-root user
RUN chown appuser:appgroup /app/server

USER appuser

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD curl -f http://localhost:8080/health || exit 1

CMD ["./server"]
