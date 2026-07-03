# MuchToDo — Backend Deployment Assessment

A Golang REST API backed by MongoDB, containerized with Docker and deployed to AWS EC2 via Terraform.

---

## Prerequisites

### Local machine
- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.5
- [Docker](https://docs.docker.com/get-docker/) >= 24
- [Docker Compose](https://docs.docker.com/compose/install/) >= 2.x (included with Docker Desktop)
- AWS CLI configured with appropriate credentials (`aws configure`)
- An SSH key pair available in AWS EC2

### AWS
- IAM user/role with permissions for EC2, VPC, ALB, and IAM
- An existing EC2 key pair for SSH access

---

## Repository Structure

```
backend-deployment-assessment/
├── terraform/
│   ├── main.tf
│   ├── variables.tf
│   ├── outputs.tf
│   ├── terraform.tfvars.example
│   └── user_data/
│       ├── backend_setup.sh
│       └── mongodb_setup.sh
├── Server/
│   └── MuchToDo/               # Golang source (cloned from upstream)
├── Dockerfile
├── docker-compose.yml
├── .dockerignore
├── .env.example
├── evidence/
│   └── (screenshots)
└── README.md
```

---

## Phase 1: Infrastructure Provisioning (Terraform)

### 1. Configure variables

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` and fill in:
- `aws_region` — your target AWS region (e.g. `eu-west-1`)
- `key_pair_name` — name of your EC2 key pair
- `my_ip` — your current public IP in CIDR notation (e.g. `203.0.113.5/32`)

> **Note:** Never commit `terraform.tfvars` — it is listed in `.gitignore`.

### 2. Initialise Terraform

```bash
terraform init
```

### 3. Review the plan

```bash
terraform plan
```

### 4. Apply

```bash
terraform apply
```

Type `yes` when prompted. Note the outputs — you will need the Bastion public IP and Backend private IP for deployment.

### Teardown

```bash
terraform destroy
```

---

## Phase 2: Local Docker Setup

### 1. Clone the application source

```bash
git clone -b feature/backend-only https://github.com/Innocent9712/much-to-do.git Server/MuchToDo
```

### 2. Configure environment

```bash
cp .env.example .env
```

Edit `.env` and set at minimum:
- `MONGO_INITDB_ROOT_USERNAME` and `MONGO_INITDB_ROOT_PASSWORD` — MongoDB root credentials
- `JWT_SECRET_KEY` — a long random string for signing tokens

### 3. Generate the MongoDB keyfile

MongoDB replica sets require a keyfile for internal authentication:

```bash
openssl rand -base64 756 > mongodb.key
chmod 400 mongodb.key
```

### 4. Build and start

```bash
docker compose up --build -d
```

### 5. Verify

```bash
# Check all containers are running
docker compose ps

# Hit the health endpoint
curl http://localhost:8080/health
```

### Useful commands

```bash
docker compose logs -f api        # tail API logs
docker compose logs -f mongodb    # tail MongoDB logs
docker compose down               # stop all containers
docker compose down -v            # stop and remove volumes (wipes data)
docker compose up -d              # start without rebuilding
```

---

## Phase 3: Deployment to EC2

### 1. SSH into the Backend server via Bastion

```bash
ssh -J ec2-user@<bastion-public-ip> ec2-user@<backend-private-ip> -i ~/.ssh/your-key.pem
```

### 2. Wait for user data to complete

The backend EC2 instance runs `backend_setup.sh` on first boot via user data. Verify Docker is ready:

```bash
docker --version
docker compose version
```

If Docker is not yet available, wait a minute and try again or check the user data log:

```bash
sudo cat /var/log/cloud-init-output.log
```

### 3. Clone the repo onto the backend server

```bash
git clone https://github.com/<your-username>/backend-deployment-assessment.git
cd backend-deployment-assessment
```

### 4. Clone the application source

```bash
git clone -b feature/backend-only https://github.com/Innocent9712/much-to-do.git Server/MuchToDo
```

### 5. Configure environment

```bash
cp .env.example .env
nano .env   # fill in your real values
```

### 6. Generate the MongoDB keyfile

```bash
openssl rand -base64 756 > mongodb.key
chmod 400 mongodb.key
```

### 7. Start the stack

```bash
docker compose up --build -d
```

### 8. Verify via ALB

```bash
curl http://<alb-dns-name>/health
```

You should receive a `200 OK` response from the API.

---

## Environment Variables Reference

| Variable | Description | Default |
|---|---|---|
| `PORT` | Port the API listens on | `8080` |
| `MONGO_URI` | Full MongoDB connection URI | — |
| `DB_NAME` | MongoDB database name | `much_todo_db` |
| `MONGO_INITDB_ROOT_USERNAME` | MongoDB root username | `root` |
| `MONGO_INITDB_ROOT_PASSWORD` | MongoDB root password | — |
| `JWT_SECRET_KEY` | Secret for signing JWT tokens | — |
| `JWT_EXPIRATION_HOURS` | JWT token expiry in hours | `72` |
| `ENABLE_CACHE` | Enable Redis caching | `false` |
| `REDIS_ADDR` | Redis address | `redis:6379` |
| `LOG_LEVEL` | Log level: DEBUG, INFO, WARN, ERROR | `INFO` |
| `LOG_FORMAT` | Log format: json or text | `json` |

---

## Services and Ports

| Service | Port | Description |
|---|---|---|
| API | 8080 | Golang REST API |
| MongoDB | 27017 | Database |
| Mongo Express | 8081 | MongoDB web UI |
| Redis | 6379 | Cache |
| Redis Commander | 8082 | Redis web UI |

---

## Security Notes

- `.env` and `terraform.tfvars` are listed in `.gitignore` and must never be committed
- `mongodb.key` is listed in `.gitignore` — generate it fresh on each server
- The API runs as a non-root user inside Docker
- In production, rotate `JWT_SECRET_KEY` and use strong MongoDB credentials
