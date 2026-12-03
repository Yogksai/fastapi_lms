# Kubernetes layout

The application remains one Python codebase, but its independently running processes
are built as separate images. This gives Kubernetes clear pod boundaries without
changing the application or duplicating domain logic.

## Application images

| Image example | Docker target | Kubernetes workload | Process |
| --- | --- | --- | --- |
| `registry.example/lms-api:TAG` | `api` | Deployment | FastAPI/uvicorn |
| `registry.example/lms-event-publisher:TAG` | `event-publisher` | Deployment | PostgreSQL outbox to RabbitMQ |
| `registry.example/lms-notification-worker:TAG` | `notification-worker` | Deployment | RabbitMQ to notification inbox |
| `registry.example/lms-migrations:TAG` | `migrations` | Job | Alembic migrations |
| `registry.example/lms-frontend:TAG` | frontend `Dockerfile` | Deployment | nginx and static React build |

Example build commands (documentation only; they are not run automatically):

```sh
docker build --target api -t registry.example/lms-api:TAG .
docker build --target event-publisher -t registry.example/lms-event-publisher:TAG .
docker build --target notification-worker -t registry.example/lms-notification-worker:TAG .
docker build --target migrations -t registry.example/lms-migrations:TAG .
docker build -t registry.example/lms-frontend:TAG ./frontend
```

Use immutable tags, preferably a Git commit SHA, rather than `latest`. The local
Compose file builds the same targets under `:local` tags.

## Recommended pod boundaries

- Run the API, frontend, event publisher, and notification worker as four separate
  Deployments. Do not put them in one multi-container pod: they have different scaling,
  rollout, resource, and failure characteristics.
- Run migrations as a separate one-shot Job before rolling out a version. Do not run
  Alembic from every API replica, because concurrent startup migrations can race.
- Run PostgreSQL, Redis, and RabbitMQ separately from application pods. For a learning
  cluster, StatefulSets with persistent volumes are useful practice. For production,
  managed services or mature operators are usually safer.
- Expose only the frontend through an Ingress. The frontend nginx proxies `/v1/` to
  the internal `api` Service. PostgreSQL, Redis, RabbitMQ, and workers need only
  `ClusterIP` Services (workers themselves need no Service).

The API needs PostgreSQL and Redis. Both workers need PostgreSQL and RabbitMQ. The
frontend needs the API Service. The migration Job needs PostgreSQL. Put ordinary
configuration in ConfigMaps and credentials/JWT signing keys in Secrets.

## Useful cluster additions

Start with these components to make the cluster feel complete:

1. An Ingress controller plus `cert-manager` for HTTPS certificates.
2. A default StorageClass and persistent volume claims for PostgreSQL and RabbitMQ.
   Redis is currently configured as a disposable cache, so persistence is optional.
3. CPU/memory requests and limits for every container, then an HPA for the API. Scale
   workers only after measuring queue depth; CPU alone may be a poor worker signal.
4. API readiness and liveness probes using `/health/ready` and `/health/live`.
   Workers currently expose no probe endpoint; Kubernetes will still restart them if
   their process exits. Add a real heartbeat before defining worker liveness probes.
5. PodDisruptionBudgets and topology spread or anti-affinity once a Deployment has
   more than one replica.
6. NetworkPolicies that allow only the dependency paths listed above. Deny direct
   external access to databases, Redis, and RabbitMQ.
7. Metrics and dashboards (Prometheus/Grafana), centralized logs (Loki or an equivalent),
   and alerting for API errors, pod restarts, database health, and RabbitMQ queue depth.
8. PostgreSQL backups with restore drills, RabbitMQ durable storage, and retention rules
   for application logs and metrics.
9. An external secret manager or Sealed Secrets instead of committing secret values.
10. CronJobs for maintenance that is safe to automate, such as expired-session cleanup,
    after the corresponding application command is implemented.

## Rollout order

For a new version: deploy infrastructure first, create/update ConfigMaps and Secrets,
run the migration Job and wait for success, then roll out the API and workers, and
finally the frontend. Keep migrations backward-compatible during rolling updates so
old and new API pods can briefly share the same database schema.

The repository's existing `deployment.yaml` is intentionally not changed here. It is
a generic draft and can be replaced later by Kubernetes manifests, Helm, or Kustomize
once image registry names, namespace, storage class, and secret-management approach
are known.
