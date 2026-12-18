# EventHub – Secure MERN Event Management System

**Atria University – Cybersecurity Sprints 1 and 2**

EventHub is a MERN-based event management application developed as part of the Cybersecurity Sprint. It allows users to register, log in, and manage their own events through a secure, authenticated web application.

## 1. Technology Stack

- **Frontend:** React + Vite
- **Backend:** Node.js + Express.js
- **Database:** MongoDB / MongoDB Atlas
- **Authentication:** JSON Web Tokens (JWT)
- **Password Security:** bcryptjs
- **Security Headers:** Helmet
- **Rate Limiting:** express-rate-limit
- **Static Security Analysis:** Semgrep and Trivy

## 2. Project Features

- User registration and login
- Secure password hashing using bcrypt
- JWT-based authentication
- Protected event management APIs
- Create, view, update, and delete events
- Event ownership verification
- Input validation and error handling
- Event date validation
- API rate limiting
- Security headers using Helmet
- Environment variables for sensitive configuration

## 3. Project Structure

```text
EventHub/
│
├── .github/
│   └── workflows/
│       └── security.yml
├── docker-compose.yml
├── devsecops.ps1
├── trivy/
│   └── trivy.yaml
│
├── backend/
│   ├── config/
│   │   └── db.js
│   ├── middleware/
│   │   └── authMiddleware.js
│   ├── models/
│   │   ├── Event.js
│   │   └── User.js
│   ├── routes/
│   │   ├── authRoutes.js
│   │   └── eventRoutes.js
│   ├── .env
│   ├── .env.example
│   ├── package.json
│   └── server.js
│
├── frontend/
│   ├── src/
│   │   ├── App.jsx
│   │   ├── App.css
│   │   └── main.jsx
│   ├── .env.example
│   ├── package.json
│   └── vite.config.js
│
├── reports/
│   ├── before/
│   │   ├── semgrep.json
│   │   ├── semgrep-custom.json
│   │   └── findings-summary.md
│   ├── after/
│   │   ├── semgrep.json
│   │   ├── semgrep-custom.json
│   │   └── findings-summary.md
│   └── comparison-report.md
│
├── semgrep-rules/
│   └── input-validation.yml
│
├── .gitignore
└── README.md
```

## 4. Requirements

- Node.js 20.19 or later
- npm
- MongoDB local installation or MongoDB Atlas account
- Python, Semgrep, Trivy, and TruffleHog for security scanning
- Visual Studio Code (recommended)

## 5. Installation and Setup

### Backend Setup

Open a terminal in the project directory:

```powershell
cd backend
npm install
```

Copy `.env.example` to `.env` and configure the required environment variables, including:

- MongoDB connection string
- JWT secret
- Server port
- Frontend client URL

Start the backend:

```powershell
npm run dev
```

If the Nodemon command fails on Windows, use:

```powershell
node server.js
```

Backend URL:

`http://localhost:5000`

### Run the Full Stack with Docker Compose

Create a root `.env` file from the example and replace the placeholder JWT secret:

```powershell
Copy-Item .env.example .env
```

Start MongoDB, the backend, and the frontend:

```powershell
docker compose up --build
```

Open `http://localhost:8080`. Compose waits for MongoDB and the backend health checks before starting dependent services. MongoDB data is stored in the `mongodb_data` volume; the database and backend ports are not published to the host.

Stop the stack with `Ctrl+C`, then run:

```powershell
docker compose down
```

### Run the Backend with Docker

Build the backend image from the repository root:

```powershell
docker build -f backend/Dockerfile -t eventhub-backend ./backend
```

Create a Docker network for the backend and frontend containers:

```powershell
docker network create eventhub
```

Run it with the required MongoDB URI and JWT secret provided at runtime:

```powershell
docker run --rm --name backend --network eventhub -p 5000:5000 `
  -e MONGO_URI="mongodb://host.docker.internal:27017/eventhub" `
  -e JWT_SECRET="replace_with_a_long_random_secret" `
  -e CLIENT_URL="http://localhost:8080" `
  eventhub-backend
```

The MongoDB service must be reachable from the container. Do not bake secrets or `.env` files into the image.

### Run the Frontend with Docker

Build and run the frontend image from the repository root. It uses `/api` and Nginx proxies API requests to the `backend` container on the shared Docker network.

```powershell
docker build -f frontend/Dockerfile -t eventhub-frontend `
  --build-arg VITE_API_URL=/api ./frontend
docker run --rm --name frontend --network eventhub -p 8080:8080 eventhub-frontend
```

Open `http://localhost:8080`. Nginx serves the built React app, falls back to `index.html` for client-side routes, and adds security headers. HSTS is not set here because this container serves HTTP; configure it at the HTTPS-terminating reverse proxy when deploying over HTTPS.

### Provision an AWS Docker Host with Terraform

The `terraform/` configuration provisions an EventHub-tagged VPC, immutable ECR repositories, a public EC2 Docker host, Systems Manager access (no inbound SSH), a web-only security group, and a private versioned S3 bucket reserved for backups. The bucket uses a customer-managed KMS key with rotation enabled; KMS keys incur AWS charges. The EC2 instance runs MongoDB, backend, and frontend containers; MongoDB persists on a Docker volume and is not published outside the host. The public IP is intentional for this single-instance HTTP deployment; use a TLS-terminating load balancer for production.

Configure AWS credentials using an AWS-supported profile or role. Create a JWT secret in AWS Secrets Manager; the secret value is generated by AWS and is not stored in Terraform state:

```powershell
aws secretsmanager create-secret `
  --region ap-south-1 `
  --name eventhub/jwt-secret `
  --generate-secret-string '{"PasswordLength":64,"ExcludePunctuation":true}' `
  --query ARN --output text
```

Copy the returned ARN into `jwt_secret_arn` in `terraform/terraform.tfvars`, and replace the example S3 bucket name with a globally unique name. Then run:

```powershell
Set-Location terraform
Copy-Item terraform.tfvars.example terraform.tfvars
terraform init
terraform fmt -check -recursive
terraform validate
terraform plan -out=tfplan
```

Ensure the selected availability zone belongs to the selected region. Review the plan, HTTP ingress CIDRs, and estimated AWS charges before applying:

```powershell
terraform apply tfplan
```

After Terraform creates the infrastructure and ECR repositories, build and publish the app images and restart the deployment through Systems Manager. The script tags both images with the source commit and UTC build time, selects that tag in Parameter Store, and deploys the same immutable release:

```powershell
Set-Location ..
.\terraform\push-images.ps1
```

The publishing identity needs ECR push, `ssm:PutParameter` for the deployment image-tag parameter, and Systems Manager command permissions. The script deploys the images and prints the EventHub URL. The instance reads the JWT secret directly from Secrets Manager at startup. The S3 bucket is reserved for future backups and is not currently used by the app.

Use the `ssm_connect_command` output to connect to the instance without opening SSH. Destroy resources only after reviewing MongoDB data and backup retention implications:

```powershell
terraform destroy
```

### Frontend Setup

Open another terminal:

```powershell
cd frontend
npm install
npm run dev
```

Frontend URL:

`http://localhost:5173`

### Health Check

Verify the backend using:

```powershell
Invoke-RestMethod -Uri "http://localhost:5000/api/health"
```

Expected response:

```json
{
  "status": "ok",
  "service": "EventHub API"
}
```

## 6. API Endpoints

| Method | Endpoint | Authentication | Purpose |
|---|---|---|---|
| GET | `/api/health` | No | API health check |
| POST | `/api/auth/register` | No | Register a user |
| POST | `/api/auth/login` | No | Authenticate a user |
| GET | `/api/events` | Yes | View own events |
| POST | `/api/events` | Yes | Create an event |
| PUT | `/api/events/:id` | Yes | Update own event |
| DELETE | `/api/events/:id` | Yes | Delete own event |

All event endpoints require a valid Bearer JWT token.

## 7. Security Controls Implemented

### Authentication and Password Security

- Passwords are hashed using bcryptjs with 12 salt rounds.
- Passwords are never returned in API responses.
- Passwords must contain at least 8 characters.
- JWT authentication protects event routes.
- JWT tokens expire after 2 hours.
- Missing JWT configuration is checked.

### Authorization

- Each event is associated with its creator through `createdBy`.
- Users can view only their own events.
- Update and delete operations verify event ownership.
- Unauthenticated requests are rejected.

### Input Validation

- Event names and venues have length restrictions.
- Event dates are validated as real calendar dates.
- Event times must follow the HH:MM format.
- Event categories are checked against an allowlist.
- Event descriptions have a maximum length.
- Event IDs are validated before database operations.

### Backend Security

- Helmet provides HTTP security headers.
- CORS restricts permitted frontend origins.
- JSON request bodies are limited to 20 KB.
- Authentication endpoints have rate limiting.
- Event endpoints have rate limiting.
- Centralized error handling avoids exposing internal error details.

## 8. Functional Testing

The application was tested against the 10 functional requirements.

| No. | Test Case | Result |
|---|---|---|
| 1 | Register a new user | Passed |
| 2 | Login with valid credentials | Passed |
| 3 | Reject invalid login credentials | Passed |
| 4 | Create an event | Passed |
| 5 | View saved events | Passed |
| 6 | Update an event | Passed |
| 7 | Delete an event | Passed |
| 8 | Logout | Passed |
| 9 | Reject unauthenticated API access | Passed |
| 10 | Verify password hashing in MongoDB | Passed |

Additional validation tests after security improvements:

- Valid event creation — Passed.
- Invalid calendar date rejection — Passed.
- Login after authentication changes — Passed.
- Registration after authentication changes — Passed.
- Event loading after backend changes — Passed.

## GitHub Actions Security Pipeline

The workflow at `.github/workflows/security.yml` runs on pushes to `main`, pull requests targeting `main`, and manual dispatch. It builds the frontend, runs Semgrep with the automatic and project-specific rules, scans the full Git history for secrets with TruffleHog, scans source dependencies and IaC plus the built backend and frontend images with Trivy using `trivy/trivy.yaml`, and runs an OWASP ZAP baseline scan against the backend health endpoint with MongoDB available.

Semgrep, Trivy, and ZAP reports are uploaded as workflow artifacts, including when their checks fail. Semgrep keeps warnings visible in its report and blocks only error-severity findings. Trivy blocks the pipeline when it finds high- or critical-severity vulnerabilities or misconfigurations. The final security gate passes only when the build and all configured security checks pass.

### Accepted Trivy exception

The Trivy report currently includes `AWS-0104` for `aws_security_group.eventhub_web` in `terraform/security.tf`: outbound HTTPS is limited to TCP 443, but its destination remains `0.0.0.0/0` so the host can reach AWS APIs, image registries, and package repositories. The gate allowlists only that exact resource and finding; the report still contains it. All other high- and critical-severity findings remain blocking. Treat this as an accepted network risk, not a zero-finding scan; remove the exception after replacing public egress with private service endpoints and private image sources.

### Local DevSecOps PowerShell Menu

Run the interactive EventHub development and security-scan menu from the project root:

```powershell
.\devsecops.ps1
```

The menu can start and stop the backend and frontend processes it launched, run Semgrep, TruffleHog, and Trivy, or start/stop the Docker Compose stack. [Install Trivy](https://trivy.dev/latest/getting-started/installation/) and make sure it is available in `PATH` before selecting option 8 or running all security scans. The local Trivy scan uses `trivy/trivy.yaml` to check source dependencies and IaC for high- and critical-severity findings. Scan output is separate from the configuration: CI reports go under `reports/trivy/`, and local scanner reports go under `reports/devsecops/`; both are ignored by Git.

## 9. Phase 2 – Semgrep Security Scanning

Semgrep was used to perform static security analysis of the EventHub application.

Check the installed version:

```powershell
semgrep --version
```

Run the automatic scan:

```powershell
semgrep scan --config auto --exclude node_modules --exclude dist --exclude build .
```

Save the baseline scan:

```powershell
semgrep scan --config auto --exclude node_modules --exclude dist --exclude build --json -o reports/before/semgrep.json .
```

### Custom Semgrep Rule

A custom rule was created in:

`semgrep-rules/input-validation.yml`

Rule ID:

`direct-request-body-in-create`

Detection pattern:

```yaml
pattern: $MODEL.create(req.body)
```

The rule checks for direct use of the complete request body in database creation operations.

Run the custom scan:

```powershell
semgrep scan --config semgrep-rules/ backend/
```

Save the custom baseline report:

```powershell
semgrep scan --config semgrep-rules/input-validation.yml --json -o reports/before/semgrep-custom.json backend/
```

### Custom Rule Verification

The custom rule was tested using a temporary JavaScript file containing:

```javascript
await Event.create(req.body);
```

Semgrep detected one finding during this controlled test. The temporary file was subsequently removed.

### TruffleHog Filesystem Scan

From the `EventHub-final` folder, run:

```powershell
trufflehog filesystem . --no-verification --exclude-paths reports/trufflehog/exclude-paths.txt
```

The exclusion skips `node_modules` dependency fixtures only; `.env` files remain in scope. A plain filesystem scan can report example MongoDB strings embedded in Mongoose dependencies. The Final scan should report no findings with the command above.

## 10. Before-and-After Scan Results

### Automatic Scan

| Metric | Before | After |
|---|---:|---:|
| Semgrep version | 1.186.0 | 1.186.0 |
| Rules executed | 251 | 251 |
| Files scanned | 24 | 28 |
| Findings | 0 | 0 |
| Blocking findings | 0 | 0 |

### Custom Scan

| Metric | Before | After |
|---|---:|---:|
| Custom rules | 1 | 1 |
| Backend files scanned | 7 | 7 |
| Findings | 0 | 0 |

**Interpretation:** The configured Semgrep rules detected no matching issues in the scanned application files. The custom rule was separately verified using a controlled test case.

Zero findings do not guarantee that the application is completely vulnerability-free.

## 11. Security Remediation

The following improvements were implemented:

1. Improved JWT authentication middleware.
2. Added JWT secret configuration checks.
3. Added validation for JWT user IDs.
4. Improved event date validation.
5. Added password minimum-length validation.
6. Improved email validation.
7. Added event API rate limiting.
8. Preserved event ownership authorization.
9. Preserved bcrypt password hashing.
10. Generated after-scan security reports.

## 12. Git Version Control

The project baseline and security improvements were committed to Git.

Important Git checkpoints:

- `f3aaeb1` – Initial MERN application baseline
- `f88fd53` – Add baseline Semgrep security scan reports
- `b6654f7` – Apply security improvements and add after-scan reports

Baseline tag:

`baseline-v1`

## 13. Important Security Notes

- Never commit `.env` files or database credentials.
- Use synthetic test accounts and event data.
- Keep `.env.example` free of real credentials.
- Review Semgrep findings manually.
- Do not treat zero static-analysis findings as proof of complete security.
- The application is an educational cybersecurity project and requires further testing before production deployment.

## 14. Sprint 2 - Cloud-Native Security and Container Hardening

Sprint 2 adds cloud security assessment (A5) and container hardening (A6) on top of the Sprint 1 application. Full numbers are in [RESULTS.md](RESULTS.md).

| Area | Tool | Result |
|---|---|---|
| Terraform (`infrastructure/`) | Checkov | 0 failed, 95 passed, 3 skipped with written reasons |
| Images and filesystem | Trivy | 0 findings (backend, frontend, filesystem) |
| AWS EC2, eu-north-1 | Prowler | 8 failed to 0 failed (29 of 29 passed) |
| Docker Compose | docker inspect | non-root, read-only filesystem, all capabilities dropped, resource limits, Docker secrets |
| Kubernetes | kubectl | non-root, read-only filesystem, RBAC, Pod Security Standard restricted enforced |

### Folders added in Sprint 2

- `infrastructure/` - Terraform for the AWS host (fixed for Checkov and Trivy)
- `docker-hardening-demos/` - A6 Docker example files
- `kubernetes/` - Kubernetes manifests (namespace, MongoDB, backend, frontend, RBAC, network policy)
- `security-reports/` - scan evidence (Prowler, Checkov, Trivy, hardening)
- `secrets/` - local secret files (never committed)

### Run the hardened Docker stack

```powershell
.\run-docker.ps1
```

Builds and starts the hardened `docker-compose.yml` and saves before and after evidence to `security-reports\hardening`.

### Run the Kubernetes hardening demo

Requires Docker Desktop with Kubernetes enabled.

```powershell
.\run-kubernetes.ps1
```

Builds the images, creates the Kubernetes secrets from `secrets\*.txt`, deploys a before version and then the hardened version, applies RBAC, network policy and the Pod Security Standard, and writes `security-reports\hardening\after\k8s\k8s-before-vs-after.md`. The app is reachable through the frontend on http://localhost:8081.

Clean up when finished:

```powershell
kubectl delete namespace eventhub-lab
docker compose down
```

### Known limitations

- Docker Desktop's network plugin does not enforce Kubernetes NetworkPolicy, so network isolation is not demonstrated on this cluster.
- Local MongoDB runs as version 4.4 because the lab CPU lacks AVX; this is local only.
- Account-level AWS findings (root hardware MFA, CloudTrail, CloudWatch alarms, password policy) are documented in the A5 report as residual risk.

### Do not commit

`secrets/`, raw Prowler output (`*.csv`, `*.html`, `*.ocsf.json` contain account details) and `security-reports/hardening/after/backend-inspect.json`. Check `.gitignore` covers them before `git add`.

---

**Project:** EventHub – Secure MERN Event Management System  
**Institution:** Atria University  
**Sprint:** Cybersecurity Sprint 1  
**Focus:** MERN Development, Application Security and DevSecOps
