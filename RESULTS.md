# EventHub - Sprint 2 Results Summary

**Student:** AU23UG019 | **Application:** MERN EventHub | **Institution:** Atria University
**Activities:** A5 (cloud security with Prowler, Trivy, Checkov) and A6 (Docker and Kubernetes hardening)

Before work lives in `EventHub with errors`, after work lives in `Final EventHub`.
Raw evidence is in `security-reports/` (see the file map at the bottom).

## 1. At a glance

| Area | Tool | Before | After |
|---|---|---|---|
| Terraform code | Checkov | 5 failed checks | **0 failed**, 95 passed, 3 skipped (documented lab risks) |
| Container images and files | Trivy | findings fixed during sprint | **0 findings** (backend image, frontend image, filesystem) |
| AWS EC2 in eu-north-1 | Prowler | 8 failed | **0 failed, 29 of 29 passed** (79 checks run) |
| AWS whole region eu-north-1 | Prowler | see A5 report | 132 checks: 74 passed, 58 failed (1 critical, 12 high, 35 medium, 10 low) - not yet re-scanned after the EC2 fixes |
| Docker Compose | docker inspect | root-capable, unlimited, secrets in env | hardened (section 3) |
| Kubernetes | kubectl | no securityContext, no limits | hardened (section 4) |

## 2. A5 - Cloud security

### 2.1 EC2 findings: 8 to 0

| Step | EC2 failures left |
|---|---|
| First EC2 scan | 8 |
| After account-level EC2 settings and default security group cleanup | 3 |
| After splitting network ACL rule 100 (rules 90 and 91 deny ports 22 and 3389; rule 100 split into allow ranges 1-21, 23-3388, 3390-65535) | 2 |
| After emptying default security group inbound and outbound rules and setting snapshot "Block all public access" | **0** |

Note: Prowler's network ACL checks ignore Deny rules, so the fix was to split the allow rule so it no longer covers ports 22 and 3389.

### 2.2 Still open (account level, not fixed in this sprint)
Root account hardware MFA (critical), CloudTrail, CloudWatch alarms, IAM password policy, S3 account-level public access block, subnet auto-assign public IP. These need account-owner changes and are listed as residual risk in the A5 report.

### 2.3 Terraform (Checkov)
Command: `docker run --rm -v "${PWD}/infrastructure:/tf" bridgecrew/checkov -d /tf --framework terraform --compact --quiet`
Result: **Passed 95, Failed 0, Skipped 3**. The three skips carry written reasons in the Terraform code (single host serves the frontend directly; S3 access logging pending; cross-region replication not needed for classroom backups).

### 2.4 Trivy
Backend image (`eventhub-backend:after`), frontend image (`eventhub-frontend:after`) and the filesystem scan (`fs-after-fixed`) all report **no findings**.

### 2.5 Semgrep and TruffleHog (Sprint 1 and DevSecOps menu)
Semgrep (Sprint 1 scan of the application code): 0 findings. TruffleHog filesystem scan: 0 verified and 0 unverified secrets.

## 3. A6 - Docker Compose hardening (Examples 1-9), backend container

| Control | Before | After |
|---|---|---|
| User | node (non-root already) | 1000:1000 |
| Root filesystem | writable | read-only; /tmp is a 64 MB tmpfs |
| Linux capabilities | Docker defaults | all dropped |
| Privilege escalation | not restricted | no-new-privileges |
| Memory and CPU | unlimited | 256 MB and 0.5 CPU |
| Processes | unlimited | limit of 100 |
| Secrets | in environment variables | files in /run/secrets (Docker secrets) |
| Database | no login | username and password |
| Network | not recorded | database network is internal; only the frontend is published, on localhost |

Evidence: `security-reports/hardening/after/` (`verify.txt`, `examples/`). Local MongoDB runs as 4.4 because this laptop's CPU lacks the AVX instructions newer versions need.

## 4. A6 - Kubernetes hardening (Examples 10-15), backend Deployment

Cluster: Docker Desktop, single node, namespace `eventhub-lab`.

| Control | Before | After |
|---|---|---|
| runAsNonRoot | not set | true |
| runAsUser | not set | 1000 |
| seccompProfile | not set | RuntimeDefault |
| allowPrivilegeEscalation | not set | false |
| readOnlyRootFilesystem | not set | true |
| Capabilities | not set | drop ALL |
| CPU / memory limits | not set | 500m / 256Mi |
| Service account token mounted | yes (default) | no |
| App health through frontend (`/api/health`) | HTTP 200 | HTTP 200 |
| RBAC (`student-viewer`) | none | can get pods, cannot delete pods |
| Pod Security Standard | none | restricted, enforced; all pods rolled out |
| Write to /app | not tested | blocked: "Read-only file system" (/tmp still works) |

### Honest limitation
Network policies were created (backend accepts only the frontend; MongoDB accepts only the backend), but **Docker Desktop's network plugin does not enforce them**: a test pod could still reach the backend. Network isolation is therefore **not demonstrated** on this cluster. It would be enforced on a cluster with a policy-capable CNI (for example Calico or Cilium).

Browser test after hardening at http://localhost:8081: login, create event and delete event all worked.

## 5. Evidence file map

| Folder | Contents |
|---|---|
| `security-reports/prowler/` | Prowler scans (`after`, `after-v2`, `baseline-after`, `compliance`, `ec2-after`, `logging`, `verification`) |
| `security-reports/checkov/` | Terraform scan (report.txt, .json, .xml) |
| `security-reports/trivy/` | Image and filesystem scans |
| `security-reports/devsecops/` | Semgrep and TruffleHog output |
| `security-reports/hardening/after/` | Docker evidence; `k8s/` holds Kubernetes evidence and `k8s-before-vs-after.md` |
| `EventHub with errors/security-reports/hardening/before/` | Before evidence for Docker and Kubernetes |

**Keep out of Git:** `secrets/`, raw Prowler CSV/HTML/JSON (they contain account details) and `backend-inspect.json`.
