-- Services only. kind has no LoadBalancer implementation, so a Service of type LoadBalancer never gets an
-- external IP and ArgoCD's built-in check reports it Progressing forever, which blocks every later sync wave.
-- Treat Services as Healthy (the built-in check only inspects LoadBalancer status, nothing else).
hs = {}
hs.status = "Healthy"
if obj.spec ~= nil and obj.spec.type == "LoadBalancer" then
  hs.message = "LoadBalancer treated as Healthy (local kind cluster has no external IP)"
end
return hs
