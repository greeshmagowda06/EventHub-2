# Kubernetes hardening - before vs after (backend Deployment)

| Control | Before | After |
|---|---|---|
| runAsNonRoot (pod) | not set | True |
| runAsUser (pod) | not set | 1000 |
| seccompProfile | not set | RuntimeDefault |
| allowPrivilegeEscalation | not set | False |
| readOnlyRootFilesystem | not set | True |
| capabilities dropped | not set | ALL |
| CPU limit | not set | 500m |
| memory limit | not set | 256Mi |
| automountServiceAccountToken | not set | False |
| Unrelated pod can reach backend | UNKNOWN: pod "test-client-40004" deleted from eventhub-lab namespace
kubectl : error: timed out waiting for the condition
At C:\Users\Greeshma Gowda\OneDrive\Desktop\Atria University\3rd year\Blockchain and CyberSecurity\Cloud-Native Security & 
Container Hardening\S2 EventHub Project\Final EventHub\run-k8s.ps1:37 char:12
+     $out = kubectl run $name -n $ns --image=busybox:1.36 --restart=Ne ...
+            ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    + CategoryInfo          : NotSpecified: (error: timed ou...r the condition:String) [], RemoteException
    + FullyQualifiedErrorId : NativeCommandError | REACHABLE |
| App still works (/api/health via frontend) | HTTP 200 through the frontend proxy | HTTP 200 through the frontend proxy |
| RBAC (student-viewer) | none | get pods yes, delete pods no (see example15-rbac.txt) |
| Pod Security Standard | none | restricted (enforce) |
