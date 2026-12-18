# A6 Docker hardening, Examples 1-9. Run from the "Final EventHub" folder.
Set-Location $PSScriptRoot
$before = "../EventHub with errors/security-reports/hardening/before"
$after  = "security-reports/hardening/after"
$demo   = "security-reports/hardening/after/examples"
New-Item -ItemType Directory -Force $before, $after, $demo | Out-Null
$names = "security-baseline","capability-demo","privilege-demo","readonly-demo","readonly-tmp-demo","resource-demo","network-frontend","network-backend","network-database"
function Run($file, $cmd) {
    "PS> $cmd" | Tee-Object -FilePath $file -Append
    Invoke-Expression "$cmd 2>&1" | ForEach-Object { "$_" } | Tee-Object -FilePath $file -Append
}
docker info *> $null
if ($LASTEXITCODE -ne 0) { Write-Host "Docker is not running. Start Docker Desktop first." -ForegroundColor Red; return }
docker rm -f $names *> $null

# Example 1 - baseline
$f = "$before/example01-baseline.txt"; Set-Content $f "Example 1 - baseline"
Run $f 'docker run -d --name security-baseline node:22-alpine sleep 3600'
Run $f 'docker exec security-baseline id'
foreach ($p in ".Config.User",".HostConfig.Privileged",".HostConfig.ReadonlyRootfs",".HostConfig.Memory",".HostConfig.CapDrop",".HostConfig.SecurityOpt") {
    Run $f "docker inspect --format '$p = {{$p}}' security-baseline"
}
Run $f 'docker exec security-baseline grep Cap /proc/1/status'
Run $f 'docker exec security-baseline sh -c "echo test > /test.txt && cat /test.txt"'
docker inspect security-baseline | Out-File "$before/container-inspect.json" -Encoding utf8

# Baseline of the EventHub stack before hardening (separate project, removed afterwards)
docker compose down *> $null
$env:JWT_SECRET = "temporary-baseline-value-only-0123456789"
$old = "docker compose -p eventhub-before --project-directory . -f '$before/docker-compose.before.yml'"
Run $f "$old up -d --build"
$id = Invoke-Expression "$old ps -q backend"
if ($id) {
    docker inspect $id | Out-File "$before/backend-inspect.json" -Encoding utf8
    Run $f "$old exec -T backend id"
    Run $f "$old ps"
}
Run $f "$old down -v"
Remove-Item Env:JWT_SECRET

# Example 2 - non-root user
$f = "$demo/example02.txt"; Set-Content $f "Example 2 - non-root"
Run $f 'docker build -t user-demo:v1 -f docker-hardening-demos/nonroot/Dockerfile.v1 docker-hardening-demos/nonroot'
Run $f 'docker run --rm user-demo:v1'
Run $f 'docker build -t user-demo:v2 -f docker-hardening-demos/nonroot/Dockerfile.v2 docker-hardening-demos/nonroot'
Run $f 'docker run --rm user-demo:v2'

# Examples 3 and 4 - capabilities and privilege escalation
$f = "$demo/example03-04.txt"; Set-Content $f "Examples 3 and 4"
Run $f 'docker run -d --name capability-demo --cap-drop=ALL node:22-alpine sleep 3600'
Run $f 'docker exec capability-demo grep Cap /proc/1/status'
Run $f 'docker run -d --name privilege-demo --user 1000:1000 --cap-drop=ALL --security-opt no-new-privileges=true node:22-alpine sleep 3600'
Run $f "docker inspect --format '{{.HostConfig.SecurityOpt}}' privilege-demo"
Run $f 'docker exec privilege-demo grep NoNewPrivs /proc/1/status'

# Example 5 - read-only filesystem
$f = "$demo/example05.txt"; Set-Content $f "Example 5 - read-only"
Run $f 'docker run -d --name readonly-demo --read-only node:22-alpine sleep 3600'
Run $f 'docker exec readonly-demo sh -c "echo test > /test.txt"'
Run $f 'docker run -d --name readonly-tmp-demo --read-only --tmpfs "/tmp:rw,noexec,nosuid,size=64m" node:22-alpine sleep 3600'
Run $f 'docker exec readonly-tmp-demo sh -c "echo test > /tmp/test.txt && cat /tmp/test.txt"'

# Example 6 - resource limits
$f = "$demo/example06.txt"; Set-Content $f "Example 6 - limits"
Run $f 'docker run -d --name resource-demo --memory=256m --memory-swap=256m --cpus=0.5 --pids-limit=100 node:22-alpine sleep 3600'
Run $f 'docker stats --no-stream resource-demo'
Run $f "docker inspect --format '{{.HostConfig.Memory}} {{.HostConfig.NanoCpus}} {{.HostConfig.PidsLimit}}' resource-demo"

# Example 7 - network isolation
$f = "$demo/example07.txt"; Set-Content $f "Example 7 - networks"
Run $f 'docker network create frontend-net'
Run $f 'docker network create --internal database-net'
Run $f 'docker run -d --name network-frontend --network frontend-net alpine sleep 3600'
Run $f 'docker run -d --name network-backend --network frontend-net alpine sleep 3600'
Run $f 'docker network connect database-net network-backend'
Run $f 'docker run -d --name network-database --network database-net alpine sleep 3600'
Run $f 'docker exec network-frontend ping -c 2 network-backend'
Run $f 'docker exec network-backend ping -c 2 network-database'
Run $f 'docker exec network-frontend ping -c 2 network-database'
docker rm -f $names *> $null
docker network rm frontend-net database-net *> $null

# Example 8 - secrets
$f = "$demo/example08.txt"; Set-Content $f "Example 8 - secrets"
Run $f 'docker compose -f docker-hardening-demos/secrets/compose.yaml up --build'
Run $f 'docker compose -f docker-hardening-demos/secrets/compose.yaml down'

# Example 9 - hardened EventHub
$f = "$after/example09-verify.txt"; Set-Content $f "Example 9 - hardened EventHub"
Run $f 'docker compose config --quiet'
Run $f 'docker compose up -d --build --wait'
Run $f 'docker compose ps'
Run $f 'docker compose logs --tail 20 backend'
Run $f 'docker compose exec -T backend id'
Run $f 'docker compose exec -T backend grep -E "CapEff|NoNewPrivs" /proc/1/status'
Run $f 'docker compose exec -T backend sh -c "echo test > /app/test.txt"'
Run $f 'docker compose exec -T backend sh -c "echo test > /tmp/test.txt && echo tmp-write-ok"'
$id = docker compose ps -q backend
if ($id) { docker inspect $id | Out-File "$after/backend-inspect.json" -Encoding utf8 }
if ($id) { Write-Host "`nDone. Open http://localhost:8080" -ForegroundColor Green }
else { Write-Host "`nThe backend did not start. Run: docker compose logs mongodb backend" -ForegroundColor Red }
