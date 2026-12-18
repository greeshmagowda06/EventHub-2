# A6 Kubernetes, Examples 10-15, for EventHub.
# Run from the "Final EventHub" folder:
#   powershell -ExecutionPolicy Bypass -File .\run-k8s.ps1
# Needs: Docker Desktop with Kubernetes enabled (single node), kubectl, and the secrets\ folder from run-a6.ps1.
# Writes BEFORE evidence to ..\EventHub with errors\security-reports\hardening\before\k8s
# and AFTER evidence to   security-reports\hardening\after\k8s
# No secret values are printed or saved.

Set-Location $PSScriptRoot
$ErrorActionPreference = "Continue"
$ns = "eventhub-lab"
$beforeDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot "..\EventHub with errors\security-reports\hardening\before\k8s"))
$afterDir  = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot "security-reports\hardening\after\k8s"))
$beforeYaml = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot "..\EventHub with errors\k8s-before"))
New-Item -ItemType Directory -Force $beforeDir, $afterDir | Out-Null
$utf8 = New-Object Text.UTF8Encoding $false

function Save($file, [scriptblock]$cmd, [string]$title) {
    $text = "PS> $title`r`n" + ((& $cmd 2>&1 | ForEach-Object { "$_" }) -join "`r`n") + "`r`n"
    [IO.File]::WriteAllText($file, $text, $utf8)
    Write-Host "  saved $(Split-Path $file -Leaf)"
}
function Step($t) { Write-Host "`n== $t" -ForegroundColor Cyan }
function Fail($m) { Write-Host $m -ForegroundColor Red; exit 1 }
function Diagnose($dir) {
    Save "$dir\diagnose.txt" { kubectl get pods -n $ns -o wide; kubectl describe pods -n $ns; kubectl logs -n $ns -l app=eventhub-backend --tail=50 --all-containers } "diagnose"
    Write-Host "Something did not start. See $dir\diagnose.txt. Common causes: ImagePullBackOff (cluster cannot see the local image), FailedMount (secret name)." -ForegroundColor Yellow
}
function WaitRollout($names, $dir) {
    foreach ($n in $names) {
        kubectl rollout status deployment/$n -n $ns --timeout=240s
        if ($LASTEXITCODE -ne 0) { Diagnose $dir; Fail "Deployment $n did not become ready." }
    }
}
function NetTest {
    $name = "test-client-" + ([guid]::NewGuid().ToString("N").Substring(0, 5))
    $out = kubectl run $name -n $ns --image=busybox:1.36 --restart=Never -i --rm --command -- sh -c "wget -T 5 -qO- http://backend:5000/api/health >/dev/null 2>&1 && echo REACHABLE || echo BLOCKED" 2>&1 | Out-String
    if ($out -match "REACHABLE") { return "REACHABLE" } elseif ($out -match "BLOCKED") { return "BLOCKED" } else { return "UNKNOWN: $($out.Trim())" }
}
function AppCheck {
    $pf = Start-Process kubectl -ArgumentList "port-forward","service/frontend","8081:8080","-n",$ns -PassThru -WindowStyle Hidden
    Start-Sleep -Seconds 6
    $r = "FAILED"
    try { $resp = Invoke-WebRequest -UseBasicParsing "http://localhost:8081/api/health" -TimeoutSec 10; $r = "HTTP $($resp.StatusCode) through the frontend proxy" } catch { $r = "FAILED: $($_.Exception.Message)" }
    Stop-Process -Id $pf.Id -Force -ErrorAction SilentlyContinue
    return $r
}
function Facts($dep) {
    $d = kubectl get deployment $dep -n $ns -o json | ConvertFrom-Json
    $s = $d.spec.template.spec
    $c = $s.containers[0]
    $f = { param($v) if ($null -eq $v -or "$v" -eq "") { "not set" } else { "$v" } }
    [ordered]@{
        "runAsNonRoot (pod)"        = & $f $s.securityContext.runAsNonRoot
        "runAsUser (pod)"           = & $f $s.securityContext.runAsUser
        "seccompProfile"            = & $f $s.securityContext.seccompProfile.type
        "allowPrivilegeEscalation"  = & $f $c.securityContext.allowPrivilegeEscalation
        "readOnlyRootFilesystem"    = & $f $c.securityContext.readOnlyRootFilesystem
        "capabilities dropped"      = & $f ($c.securityContext.capabilities.drop -join ",")
        "CPU limit"                 = & $f $c.resources.limits.cpu
        "memory limit"              = & $f $c.resources.limits.memory
        "automountServiceAccountToken" = & $f $s.automountServiceAccountToken
    }
}

# ---------------------------------------------------------------- checks
Step "Checks"
kubectl version --client *> $null
if ($LASTEXITCODE -ne 0) { Fail "kubectl not found. Install it or enable Kubernetes in Docker Desktop." }
kubectl config use-context docker-desktop *> $null
kubectl get nodes *> $null
if ($LASTEXITCODE -ne 0) { Fail "Cannot reach the cluster. Docker Desktop > Settings > Kubernetes > Enable Kubernetes (single node), wait until it is running, then run this again." }
foreach ($f in "secrets\jwt_secret.txt", "secrets\mongo_password.txt", "secrets\mongo_uri.txt") {
    if (-not (Test-Path $f)) { Fail "Missing $f. Run run-a6.ps1 first (it creates the secrets folder)." }
}
if (-not (Select-String -Path "secrets\mongo_uri.txt" -Pattern "@mongodb:27017" -Quiet)) { Write-Host "Warning: mongo_uri.txt should point at host 'mongodb'." -ForegroundColor Yellow }

# ---------------------------------------------------------------- Example 10
Step "Example 10 - cluster and namespace"
Save "$afterDir\example10-cluster.txt" {
    kubectl version --client
    kubectl config get-contexts
    kubectl cluster-info
    kubectl get nodes -o wide
    kubectl get namespaces
} "kubectl version / contexts / cluster-info / get nodes / get namespaces"
kubectl apply -f kubernetes\namespace.yaml | Out-Null

# ---------------------------------------------------------------- images + secrets
Step "Build images (Example 14.3)"
docker build -t eventhub-backend:k8s ./backend
if ($LASTEXITCODE -ne 0) { Fail "Backend image build failed." }
docker build -t eventhub-frontend:k8s --build-arg VITE_API_URL=/api ./frontend
if ($LASTEXITCODE -ne 0) { Fail "Frontend image build failed." }

Step "Secrets (Example 14.4) - values are never printed"
kubectl delete secret eventhub-app-secrets eventhub-mongo-secret -n $ns --ignore-not-found | Out-Null
kubectl create secret generic eventhub-app-secrets --from-file=mongo_uri=./secrets/mongo_uri.txt --from-file=jwt_secret=./secrets/jwt_secret.txt -n $ns | Out-Null
kubectl create secret generic eventhub-mongo-secret --from-file=mongo_password=./secrets/mongo_password.txt -n $ns | Out-Null
Save "$afterDir\example14-secrets-list.txt" { kubectl get secrets -n $ns } "kubectl get secrets -n $ns   (names only)"

# ---------------------------------------------------------------- BEFORE
Step "BEFORE: deploy EventHub without Example 15 controls"
kubectl apply -f "$beforeYaml\mongodb.yaml" -f "$beforeYaml\backend.yaml" -f "$beforeYaml\frontend.yaml" | Out-Null
WaitRollout @("eventhub-mongodb", "eventhub-backend", "eventhub-frontend") $beforeDir

Save "$beforeDir\example14-resources.txt" { kubectl get deployments, pods, services -n $ns -o wide } "kubectl get deployments,pods,services -n $ns -o wide"
Save "$beforeDir\example15-backend-user.txt" { kubectl exec deployment/eventhub-backend -n $ns -- id } "kubectl exec deployment/eventhub-backend -- id"
Save "$beforeDir\example15-backend-write-test.txt" {
    kubectl exec deployment/eventhub-backend -n $ns -- sh -c "touch /app/security-test.txt && echo WRITE-TO-ROOT-FILESYSTEM-SUCCEEDED"
} "touch /app/security-test.txt (root filesystem)"
Save "$beforeDir\example15-backend-capabilities.txt" {
    kubectl exec deployment/eventhub-backend -n $ns -- sh -c "grep -E 'CapEff|CapBnd|NoNewPrivs' /proc/1/status"
} "grep Cap /proc/1/status"
Save "$beforeDir\example15-api-token-mounted.txt" {
    kubectl exec deployment/eventhub-backend -n $ns -- sh -c "ls /var/run/secrets/kubernetes.io/serviceaccount 2>&1"
} "ls /var/run/secrets/kubernetes.io/serviceaccount"
Save "$beforeDir\example15-mongodb-user.txt" { kubectl exec deployment/eventhub-mongodb -n $ns -- id } "kubectl exec deployment/eventhub-mongodb -- id"
$beforeNet = NetTest
Save "$beforeDir\example15-network-test-unrelated-pod.txt" { "Unrelated pod -> http://backend:5000/api/health : $beforeNet" } "busybox test-client -> backend (no NetworkPolicy yet)"
$beforeApp = AppCheck
Save "$beforeDir\example14-app-check.txt" { "Frontend /api/health: $beforeApp" } "port-forward service/frontend 8081:8080 then GET /api/health"
$beforeFacts = Facts "eventhub-backend"
Save "$beforeDir\deployment-backend.yaml" { kubectl get deployment eventhub-backend -n $ns -o yaml } "kubectl get deployment eventhub-backend -o yaml"
Save "$beforeDir\deployment-frontend.yaml" { kubectl get deployment eventhub-frontend -n $ns -o yaml } "kubectl get deployment eventhub-frontend -o yaml"
Save "$beforeDir\networkpolicies-rbac.txt" { kubectl get networkpolicies -n $ns; kubectl get roles, rolebindings -n $ns; kubectl get namespace $ns --show-labels } "networkpolicies / roles / namespace labels"

# ---------------------------------------------------------------- AFTER
Step "AFTER: apply hardened manifests (Example 15.3 - 15.4)"
kubectl apply -f kubernetes\mongodb.yaml -f kubernetes\backend.yaml -f kubernetes\frontend.yaml | Out-Null
WaitRollout @("eventhub-mongodb", "eventhub-backend", "eventhub-frontend") $afterDir

Step "RBAC (Example 15.5)"
kubectl apply -f kubernetes\rbac.yaml | Out-Null
Save "$afterDir\example15-rbac.txt" {
    kubectl get serviceaccounts, roles, rolebindings -n $ns
    "--- can student-viewer get pods?"
    kubectl auth can-i get pods --as=system:serviceaccount:eventhub-lab:student-viewer -n $ns
    "--- can student-viewer delete pods?"
    kubectl auth can-i delete pods --as=system:serviceaccount:eventhub-lab:student-viewer -n $ns
} "kubectl auth can-i (get / delete) as student-viewer"

Step "Network Policies (Example 15.6)"
kubectl apply -f kubernetes\network-policy.yaml | Out-Null
Start-Sleep -Seconds 5
$afterNet = NetTest
Save "$afterDir\example15-network-test-unrelated-pod.txt" {
    kubectl get networkpolicy -n $ns
    "Unrelated pod -> http://backend:5000/api/health : $afterNet   (before the policy it was: $beforeNet)"
    if ($afterNet -eq "REACHABLE") { "NOTE: the policy objects exist but this cluster's network plugin does not enforce them. Say this in the report; do not claim isolation." }
} "busybox test-client -> backend (after NetworkPolicy)"
Save "$afterDir\example15-frontend-to-backend.txt" {
    kubectl exec deployment/eventhub-frontend -n $ns -- sh -c "wget -T 5 -qO- http://backend:5000/api/health && echo && echo FRONTEND-TO-BACKEND-OK"
} "frontend pod -> backend (must still work)"

Step "Pod Security Standards (Example 15.7)"
kubectl label namespace $ns pod-security.kubernetes.io/warn=restricted --overwrite | Out-Null
Save "$afterDir\example15-pss-dry-run.txt" {
    kubectl apply --dry-run=server -f kubernetes\mongodb.yaml
    kubectl apply --dry-run=server -f kubernetes\backend.yaml
    kubectl apply --dry-run=server -f kubernetes\frontend.yaml
} "kubectl apply --dry-run=server (warn=restricted; no warnings means compliant)"
kubectl label namespace $ns pod-security.kubernetes.io/enforce=restricted --overwrite | Out-Null
kubectl rollout restart deployment/eventhub-mongodb deployment/eventhub-backend deployment/eventhub-frontend -n $ns | Out-Null
WaitRollout @("eventhub-mongodb", "eventhub-backend", "eventhub-frontend") $afterDir
Save "$afterDir\example15-pss-enforced.txt" { kubectl get namespace $ns --show-labels; kubectl get pods -n $ns } "namespace labels + pods after enforce=restricted restart"

Step "Final verification (Example 15.8)"
Save "$afterDir\example14-resources.txt" { kubectl get deployments, pods, services -n $ns -o wide } "kubectl get deployments,pods,services -n $ns -o wide"
Save "$afterDir\example15-backend-user.txt" { kubectl exec deployment/eventhub-backend -n $ns -- id } "kubectl exec deployment/eventhub-backend -- id"
Save "$afterDir\example15-backend-write-test.txt" {
    kubectl exec deployment/eventhub-backend -n $ns -- touch /app/security-test.txt
    "--- /tmp must still be writable:"
    kubectl exec deployment/eventhub-backend -n $ns -- sh -c "touch /tmp/security-test.txt && echo TMP-WRITE-OK"
} "touch /app/security-test.txt (expect Read-only file system) and /tmp (expect OK)"
Save "$afterDir\example15-backend-capabilities.txt" {
    kubectl exec deployment/eventhub-backend -n $ns -- sh -c "grep -E 'CapEff|CapBnd|NoNewPrivs' /proc/1/status"
} "grep Cap /proc/1/status"
Save "$afterDir\example15-api-token-mounted.txt" {
    kubectl exec deployment/eventhub-backend -n $ns -- sh -c "ls /var/run/secrets/kubernetes.io/serviceaccount 2>&1"
} "ls /var/run/secrets/kubernetes.io/serviceaccount (expect: no such file)"
Save "$afterDir\example15-mongodb-user.txt" { kubectl exec deployment/eventhub-mongodb -n $ns -- id } "kubectl exec deployment/eventhub-mongodb -- id"
$afterApp = AppCheck
Save "$afterDir\example14-app-check.txt" { "Frontend /api/health: $afterApp" } "port-forward service/frontend 8081:8080 then GET /api/health"
$afterFacts = Facts "eventhub-backend"
Save "$afterDir\deployment-backend.yaml" { kubectl get deployment eventhub-backend -n $ns -o yaml } "kubectl get deployment eventhub-backend -o yaml"
Save "$afterDir\deployment-frontend.yaml" { kubectl get deployment eventhub-frontend -n $ns -o yaml } "kubectl get deployment eventhub-frontend -o yaml"
Save "$afterDir\networkpolicies-rbac.txt" { kubectl get networkpolicies -n $ns; kubectl get roles, rolebindings -n $ns } "networkpolicies / roles"

# ---------------------------------------------------------------- comparison
$rows = @("| Control | Before | After |", "|---|---|---|")
foreach ($k in $afterFacts.Keys) { $rows += "| $k | $($beforeFacts[$k]) | $($afterFacts[$k]) |" }
$rows += "| Unrelated pod can reach backend | $beforeNet | $afterNet |"
$rows += "| App still works (/api/health via frontend) | $beforeApp | $afterApp |"
$rows += "| RBAC (student-viewer) | none | get pods yes, delete pods no (see example15-rbac.txt) |"
$rows += "| Pod Security Standard | none | restricted (enforce) |"
$md = "# Kubernetes hardening - before vs after (backend Deployment)`r`n`r`n" + ($rows -join "`r`n") + "`r`n"
[IO.File]::WriteAllText("$afterDir\k8s-before-vs-after.md", $md, $utf8)
[IO.File]::WriteAllText("$beforeDir\README.txt", "Before evidence for A6 Examples 14-15. Comparison table: ..\..\..\..\Final EventHub\security-reports\hardening\after\k8s\k8s-before-vs-after.md", $utf8)

Write-Host "`nDone. Evidence:`n  $beforeDir`n  $afterDir" -ForegroundColor Green
Write-Host "Try the app: kubectl port-forward service/frontend 8081:8080 -n $ns   then open http://localhost:8081"
Write-Host "Clean up later: kubectl delete namespace $ns"

