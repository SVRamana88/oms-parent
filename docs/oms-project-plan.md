# Microservices Order Management System — Complete Project Plan

> **Stack:** Java 25 · Spring Boot 4.0.6 · Apache Kafka 4.2.0 (KRaft) · PostgreSQL 18.3 · Docker / Compose latest · Razorpay

---

## Architecture Overview

```
                        ┌─────────────────────────┐
                        │     Client / Browser     │
                        └────────────┬────────────┘
                                     │ HTTPS
                        ┌────────────▼────────────┐
                        │    Spring Cloud Gateway   │
                        │         :8080             │
                        │  JWT filter · routing     │
                        └──┬────┬────┬────┬───┬───┘
                REST (sync) │    │    │    │   │
          ┌─────────────────┘    │    │    │   └──────────────────┐
          │              ┌───────┘    └──────┐                    │
          │              │                   │                    │
 ┌────────▼──────┐ ┌─────▼──────┐ ┌─────────▼─────┐ ┌──────────▼────────┐ ┌──────────────────┐
 │  User Service │ │Order Service│ │Inventory Service│ │ Payment Service   │ │Notification Svc  │
 │    :8081      │ │   :8082     │ │    :8083        │ │    :8084          │ │     :8085        │
 └──────┬────────┘ └──────┬──────┘ └────────┬────────┘ └──────┬────────────┘ └────────┬─────────┘
        │                 │                  │                  │                       │
        │         ┌───────▼──────────────────▼──────────────────▼───────┐              │
        │         │              Apache Kafka 4.2 — KRaft :9092          │◄─────────────┘
        │         │                                                       │
        │         │   Topics: order.created  · inventory.reserved        │
        │         │           payment.success · payment.failed            │
        │         │           order.confirmed · order.cancelled           │
        │         └───────────────────────────────────────────────────────┘
        │
        │  Each service owns its own database (database-per-service pattern)
        │
 ┌──────▼──────┐ ┌────────────┐ ┌──────────────┐ ┌─────────────┐ ┌───────────────┐
 │  users_db   │ │  orders_db │ │ inventory_db │ │ payments_db │ │   notif_db    │
 │ PostgreSQL  │ │ PostgreSQL │ │  PostgreSQL  │ │  PostgreSQL │ │  PostgreSQL   │
 │    18.3     │ │    18.3    │ │     18.3     │ │     18.3    │ │     18.3      │
 └─────────────┘ └────────────┘ └──────────────┘ └──────┬──────┘ └───────────────┘
                                                         │
                                                ┌────────▼──────────┐
                                                │     Razorpay      │
                                                │  Payment Gateway  │
                                                │  (external SaaS)  │
                                                └───────────────────┘
```

---

## Tech Stack

| Technology      | Version     | Key Note                                              |
|-----------------|-------------|-------------------------------------------------------|
| Java            | 25 (LTS)    | Use `--enable-preview` for newer features             |
| Spring Boot     | 4.0.6       | Built on Spring Framework 7, Jakarta EE 11            |
| Apache Kafka    | 4.2.0       | KRaft only — zero ZooKeeper                           |
| PostgreSQL      | 18.3        | Use `uuidv7()` as primary key — better B-tree perf    |
| Docker / Compose| latest      | Multi-stage builds, one `compose.yml` at root         |
| Razorpay SDK    | 1.4.x       | `com.razorpay:razorpay-java`                          |
| Spring Cloud    | 2025.x      | Gateway, LoadBalancer                                 |

---

## Project Structure

```
oms-parent/
├── pom.xml                        ← parent POM, dependency management
├── compose.yml                    ← orchestrates all containers
├── api-gateway/
│   ├── Dockerfile
│   └── src/
├── user-service/
│   ├── Dockerfile
│   └── src/
├── order-service/
│   ├── Dockerfile
│   └── src/
├── inventory-service/
│   ├── Dockerfile
│   └── src/
├── payment-service/
│   ├── Dockerfile
│   └── src/
├── notification-service/
│   ├── Dockerfile
│   └── src/
└── docs/
    └── kafka-topic-design.md
```

---

## Kafka Topics — Complete Reference

| Topic                  | Producer          | Consumer(s)                          | Trigger                                 |
|------------------------|-------------------|--------------------------------------|-----------------------------------------|
| `order.created`        | Order Service     | Inventory Service                    | New order placed by user                |
| `inventory.reserved`   | Inventory Service | Payment Service                      | Stock reserved successfully             |
| `payment.success`      | Payment Service   | Order Service                        | Razorpay webhook — payment captured     |
| `payment.failed`       | Payment Service   | Order Service                        | Razorpay webhook — payment failed       |
| `order.confirmed`      | Order Service     | Notification Service                 | Order status set to CONFIRMED           |
| `order.cancelled`      | Order Service     | Inventory Service, Notification Svc  | Payment failed or manual cancellation   |

### Saga flow — happy path

```
User places order
      │
      ▼
Order Service — publishes ──► order.created
                                    │
                                    ▼
                        Inventory Service reserves stock
                        publishes ──► inventory.reserved
                                            │
                                            ▼
                                Payment Service calls Razorpay API
                                Returns razorpay_order_id to client
                                [User completes checkout in browser]
                                Razorpay calls webhook
                                Payment Service verifies HMAC signature
                                publishes ──► payment.success
                                                    │
                                                    ▼
                                        Order Service sets CONFIRMED
                                        publishes ──► order.confirmed
                                                            │
                                                            ▼
                                                Notification Service logs / emails
```

### Saga flow — payment failure (compensating transaction)

```
Razorpay webhook — payment.failed
      │
      ▼
Order Service sets CANCELLED
publishes ──► order.cancelled
                    │
                    ▼
        Inventory Service releases reserved stock
        Notification Service notifies user of failure
```

---

## REST API Reference

### User Service — :8081

| Method | Endpoint                         | Auth     | Description                        |
|--------|----------------------------------|----------|------------------------------------|
| POST   | `/api/v1/auth/register`          | Public   | Register new user                  |
| POST   | `/api/v1/auth/login`             | Public   | Login, returns signed JWT (RS256)  |
| GET    | `/api/v1/users/{id}`             | JWT      | Get user profile                   |
| PUT    | `/api/v1/users/{id}`             | JWT      | Update user profile                |

**Key implementation details:**
- Password hashed with BCrypt
- JWT signed with RS256 (asymmetric) — private key in User Service, public key distributed to Gateway
- Primary key: `uuidv7()` from PostgreSQL 18 — time-ordered, better index performance than UUIDv4

---

### Order Service — :8082

| Method | Endpoint                         | Auth     | Description                                   |
|--------|----------------------------------|----------|-----------------------------------------------|
| POST   | `/api/v1/orders`                 | JWT      | Place new order — triggers saga               |
| GET    | `/api/v1/orders/{id}`            | JWT      | Get order details with current status         |
| GET    | `/api/v1/orders/user/{userId}`   | JWT      | List all orders for a user                    |
| PATCH  | `/api/v1/orders/{id}/cancel`     | JWT      | Cancel order — publishes order.cancelled      |

**Order status state machine:**
```
PENDING ──► CONFIRMED ──► SHIPPED ──► DELIVERED
   └──► CANCELLED   (allowed from PENDING or CONFIRMED only)
```

**Kafka produced:** `order.created`, `order.confirmed`, `order.cancelled`  
**Kafka consumed:** `payment.success`, `payment.failed`

---

### Inventory Service — :8083

| Method | Endpoint                              | Auth     | Description                                      |
|--------|---------------------------------------|----------|--------------------------------------------------|
| POST   | `/api/v1/products`                    | JWT      | Create product with stock quantity               |
| GET    | `/api/v1/products`                    | JWT      | List all products                                |
| GET    | `/api/v1/products/{id}`               | JWT      | Get product with current stock                  |
| PUT    | `/api/v1/products/{id}`               | JWT      | Update product details                           |
| PUT    | `/api/v1/products/{id}/reserve`       | Internal | Reserve stock (called via Kafka consumer)         |
| PUT    | `/api/v1/products/{id}/release`       | Internal | Release stock on cancellation                    |
| DELETE | `/api/v1/products/{id}`               | JWT      | Delete product                                   |

**Key implementation detail — optimistic locking:**  
`@Version Long version` on `Product` entity. Concurrent reservation attempts get `OptimisticLockException` → HTTP 409 Conflict. Prevents overselling without pessimistic DB locks.

**Kafka produced:** `inventory.reserved`  
**Kafka consumed:** `order.created`, `order.cancelled`

---

### Payment Service — :8084

| Method | Endpoint                         | Auth     | Description                                         |
|--------|----------------------------------|----------|-----------------------------------------------------|
| POST   | `/api/v1/payments/initiate`      | JWT      | Creates Razorpay order, returns `razorpay_order_id` |
| POST   | `/api/v1/payments/webhook`       | Public*  | Razorpay webhook — verifies HMAC, triggers saga     |
| GET    | `/api/v1/payments/{orderId}`     | JWT      | Get payment status for an order                     |

*Webhook endpoint is public but protected by HMAC-SHA256 signature verification.

**Razorpay integration flow:**
```
1. Client calls POST /payments/initiate
2. Payment Service calls Razorpay API → gets razorpay_order_id
3. Client loads Razorpay JS SDK, opens checkout modal
4. User completes payment (card / UPI / netbanking)
5. Razorpay calls POST /payments/webhook with X-Razorpay-Signature header
6. Payment Service verifies: HMAC-SHA256(key_secret, razorpay_order_id + "|" + razorpay_payment_id)
7. On match → publish payment.success or payment.failed to Kafka
```

**Environment variables (never hardcode):**
```
RAZORPAY_KEY_ID=rzp_test_xxxxx
RAZORPAY_KEY_SECRET=xxxxxxxxxxxxxxxx
RAZORPAY_WEBHOOK_SECRET=xxxxxxxxxxxxxxxx
```

**Amount note:** Razorpay uses paise — ₹500 = `50000` in API calls.

**Kafka produced:** `payment.success`, `payment.failed`  
**Kafka consumed:** `inventory.reserved`

---

### Notification Service — :8085

No REST endpoints exposed through Gateway. Pure Kafka consumer.

| Kafka Topic Consumed | Action                                                    |
|----------------------|-----------------------------------------------------------|
| `order.confirmed`    | Log structured event, persist to notif_db, send email     |
| `order.cancelled`    | Log structured event, persist to notif_db, notify user    |

**Design note:** The email sender is swappable (SMTP today, AWS SES / SendGrid tomorrow) without any change to producers. Mention this as "designed for extensibility" in interviews.

---

### API Gateway — :8080

No business logic. Configuration only.

| Route Prefix           | Downstream Service   |
|------------------------|----------------------|
| `/api/v1/auth/**`      | user-service:8081    |
| `/api/v1/users/**`     | user-service:8081    |
| `/api/v1/orders/**`    | order-service:8082   |
| `/api/v1/products/**`  | inventory-service:8083|
| `/api/v1/payments/**`  | payment-service:8084 |

**Global filters applied to all routes except `/api/v1/auth/**`:**
- JWT validation filter (RS256 public key)
- Request logging filter
- CORS filter

---

## Database Schema — Per Service

### users_db

```
users
├── id            UUID (uuidv7() default)  PK
├── email         VARCHAR(255)             UNIQUE NOT NULL
├── password_hash VARCHAR(255)             NOT NULL
├── full_name     VARCHAR(255)
├── role          VARCHAR(50)              DEFAULT 'CUSTOMER'
├── created_at    TIMESTAMPTZ              DEFAULT now()
└── updated_at    TIMESTAMPTZ
```

### orders_db

```
orders
├── id            UUID (uuidv7() default)  PK
├── user_id       UUID                     NOT NULL (reference — no FK across services)
├── status        VARCHAR(50)              NOT NULL  (PENDING/CONFIRMED/SHIPPED/DELIVERED/CANCELLED)
├── total_amount  NUMERIC(10,2)            NOT NULL
├── currency      VARCHAR(3)               DEFAULT 'INR'
├── created_at    TIMESTAMPTZ              DEFAULT now()
└── updated_at    TIMESTAMPTZ

order_items
├── id            UUID (uuidv7() default)  PK
├── order_id      UUID                     FK → orders.id
├── product_id    UUID                     NOT NULL
├── product_name  VARCHAR(255)             NOT NULL  (snapshot at order time)
├── quantity      INT                      NOT NULL
└── unit_price    NUMERIC(10,2)            NOT NULL
```

### inventory_db

```
products
├── id            UUID (uuidv7() default)  PK
├── name          VARCHAR(255)             NOT NULL
├── description   TEXT
├── price         NUMERIC(10,2)            NOT NULL
├── stock_qty     INT                      NOT NULL DEFAULT 0
├── reserved_qty  INT                      NOT NULL DEFAULT 0
├── version       BIGINT                   NOT NULL DEFAULT 0   ← optimistic lock
├── created_at    TIMESTAMPTZ              DEFAULT now()
└── updated_at    TIMESTAMPTZ
```

### payments_db

```
payments
├── id                  UUID (uuidv7() default)  PK
├── order_id            UUID                     NOT NULL
├── user_id             UUID                     NOT NULL
├── razorpay_order_id   VARCHAR(255)             UNIQUE
├── razorpay_payment_id VARCHAR(255)
├── amount              BIGINT                   NOT NULL  (paise)
├── currency            VARCHAR(3)               DEFAULT 'INR'
├── status              VARCHAR(50)              NOT NULL  (PENDING/SUCCESS/FAILED)
├── created_at          TIMESTAMPTZ              DEFAULT now()
└── updated_at          TIMESTAMPTZ
```

### notif_db

```
notifications
├── id            UUID (uuidv7() default)  PK
├── order_id      UUID                     NOT NULL
├── user_id       UUID                     NOT NULL
├── type          VARCHAR(100)             NOT NULL  (ORDER_CONFIRMED / ORDER_CANCELLED)
├── message       TEXT
├── sent_at       TIMESTAMPTZ              DEFAULT now()
└── status        VARCHAR(50)              DEFAULT 'SENT'
```

---

## Docker Compose — Services Overview

```
compose.yml
├── kafka              apache/kafka:4.2.0  — KRaft mode, :9092
├── postgres-users     postgres:18.3       — :5432, volume: users_data
├── postgres-orders    postgres:18.3       — :5433, volume: orders_data
├── postgres-inventory postgres:18.3       — :5434, volume: inventory_data
├── postgres-payments  postgres:18.3       — :5435, volume: payments_data
├── postgres-notif     postgres:18.3       — :5436, volume: notif_data
├── api-gateway        build: ./api-gateway        — :8080
├── user-service       build: ./user-service       — :8081
├── order-service      build: ./order-service      — :8082
├── inventory-service  build: ./inventory-service  — :8083
├── payment-service    build: ./payment-service    — :8084
└── notification-service build: ./notification-service — :8085
```

**Kafka KRaft environment (no ZooKeeper):**
```
KAFKA_PROCESS_ROLES=broker,controller
KAFKA_NODE_ID=1
KAFKA_CONTROLLER_QUORUM_VOTERS=1@kafka:9093
KAFKA_LISTENERS=PLAINTEXT://:9092,CONTROLLER://:9093
KAFKA_ADVERTISED_LISTENERS=PLAINTEXT://kafka:9092
```

**Each service Dockerfile — multi-stage build:**
```dockerfile
FROM eclipse-temurin:25-jdk AS builder
WORKDIR /app
COPY . .
RUN ./mvnw package -DskipTests

FROM eclipse-temurin:25-jre
WORKDIR /app
COPY --from=builder /app/target/*.jar app.jar
ENTRYPOINT ["java", "-jar", "app.jar"]
```

Multi-stage build reduces image size ~60% vs single-stage.

---

## Build Order & Timeline

| Phase | What to build                              | Days  |
|-------|--------------------------------------------|-------|
| 1     | Maven multi-module scaffold + parent POM   | 1     |
| 2     | User Service + JWT (RS256)                 | 2–3   |
| 3     | Inventory Service + optimistic locking     | 4–5   |
| 4     | Payment Service + Razorpay integration     | 6–8   |
| 5     | Order Service + saga orchestration         | 9–11  |
| 6     | API Gateway + JWT filter + routing         | 12–13 |
| 7     | Notification Service + Kafka consumer      | 14    |
| 8     | Docker Compose + multi-stage Dockerfiles   | 15–16 |
| 9     | Integration tests (Testcontainers)         | 17    |
| 10    | README + curl examples + docs/             | 18    |

**Total: ~18 days at 2–3 hours/day**

---

## Razorpay Local Development Setup

Razorpay webhooks require a public URL. Use ngrok for local dev:

```bash
# Terminal 1 — start your payment service
./mvnw spring-boot:run

# Terminal 2 — expose it publicly
ngrok http 8084
# Output: https://abc123.ngrok.io → localhost:8084
```

Set `https://abc123.ngrok.io/api/v1/payments/webhook` in:  
Razorpay Dashboard → Settings → Webhooks → Add New Webhook

**Test credentials:**
- Card success: `4111 1111 1111 1111` (any future expiry, any CVV)
- Card failure: `4000 0000 0000 0002`
- UPI success: `success@razorpay`

---

## Key Design Decisions

### 1. RS256 JWT (asymmetric) over HMAC (symmetric)
User Service holds the private key and signs tokens. Gateway and all downstream services hold only the public key for verification. No service other than User Service can issue tokens — even if a downstream service is compromised.

### 2. UUIDv7 as primary keys
PostgreSQL 18's built-in `uuidv7()` generates time-ordered UUIDs. Unlike random UUIDv4, these insert in order into B-tree indexes, eliminating page splits and dramatically reducing write amplification at scale. Strong interview talking point.

### 3. Optimistic locking for inventory
`@Version` annotation on `Product` entity. No pessimistic DB locks, no serialized transactions. Two concurrent reservation requests for the last item — one succeeds, one gets HTTP 409. High throughput, correct behaviour.

### 4. Database-per-service (no shared DB)
Each service owns its schema entirely. Services reference other services' data by ID only — never by foreign key across databases. `order_items` stores a snapshot of `product_name` and `unit_price` at order time, so a product price change doesn't corrupt historical orders.

### 5. Choreography-based saga (no saga orchestrator)
Services communicate via Kafka events with no central coordinator. Each service reacts to events and publishes its own. Simpler to build and operate than an orchestrated saga, and sufficient for this number of services.

### 6. Webhook HMAC verification
Never trust a Razorpay webhook without verifying the `X-Razorpay-Signature` header. Verification: `HMAC-SHA256(webhook_secret, payload_body)`. Any mismatch → 400 Bad Request, event ignored.

---

## Resume Bullets (final versions)

- Architected a distributed order management system using Spring Boot 4 microservices with five isolated PostgreSQL 18 databases, implementing the database-per-service pattern for full bounded-context separation.

- Implemented a choreography-based Saga pattern across Order, Inventory, Payment, and Notification services using Apache Kafka 4.2 (KRaft), with compensating transactions that automatically release reserved inventory on payment failure.

- Integrated Razorpay payment gateway with HMAC-SHA256 webhook signature verification, handling asynchronous payment confirmation within the saga to ensure eventual consistency across services.

- Secured all inter-service communication via RS256 JWT tokens validated at the Spring Cloud Gateway, using asymmetric key distribution so downstream services never hold signing secrets.

- Containerised all services with multi-stage Docker builds (~60% smaller images) and orchestrated eleven containers using Docker Compose, including separate PostgreSQL instances per service and a KRaft-mode Kafka broker.

- Implemented optimistic locking (`@Version`) on the Inventory Service to handle concurrent stock reservation without pessimistic DB locks, returning HTTP 409 on contention.

- Used PostgreSQL 18's built-in `uuidv7()` for time-ordered primary keys across all services, improving B-tree index write performance over random UUIDv4.

---

## What to Say in Interviews

**"Why Kafka instead of REST for inter-service calls?"**  
REST creates temporal coupling — if Inventory Service is down, the order fails. Kafka decouples producers from consumers. Order Service publishes `order.created` and moves on; Inventory Service processes it when it's ready. The system degrades gracefully rather than failing hard.

**"How do you handle payment failure?"**  
The Razorpay webhook triggers `payment.failed` on Kafka. Order Service consumes it, sets the order to CANCELLED, and publishes `order.cancelled`. Inventory Service consumes that and calls `release()` to restore the reserved stock. This is a compensating transaction — the saga unwinds automatically with no manual intervention.

**"What happens if a Kafka consumer crashes mid-processing?"**  
Kafka consumer offsets are committed only after successful processing (manual acknowledgement mode in Spring Kafka). If a service crashes before committing, the message is redelivered on restart. Services are designed to be idempotent — processing the same event twice produces the same result.

**"Why separate databases per service?"**  
A shared database is a shared contract. Any service can read or write any table, creating invisible coupling. Schema changes in one service break others. With separate databases, each service's schema is an internal implementation detail. Services communicate only through APIs and events.
