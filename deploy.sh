#!/bin/bash
set -e

echo "=== Развёртывание распределённой системы логирования с Istio ==="

KUBECTL=(kubectl)
if [ -n "${KUBE_CONTEXT:-}" ]; then
    KUBECTL=(kubectl --context "$KUBE_CONTEXT")
    echo "Используем Kubernetes context: $KUBE_CONTEXT"
fi

# --- Установка Istio ---

echo ""
echo "[1/14] Проверка и установка istioctl..."
if command -v istioctl &> /dev/null; then
    ISTIOCTL_BIN="$(command -v istioctl)"
    echo "istioctl найден: $("$ISTIOCTL_BIN" version --remote=false)"
elif compgen -G "istio-*/bin/istioctl" > /dev/null; then
    ISTIOCTL_BIN="$PWD/$(ls -dt istio-*/bin/istioctl | head -n 1)"
    export PATH="$(dirname "$ISTIOCTL_BIN"):$PATH"
    echo "istioctl найден локально: $("$ISTIOCTL_BIN" version --remote=false)"
else
    echo "istioctl не найден, скачиваю..."
    curl -L https://istio.io/downloadIstio | sh -
    ISTIO_DIR="$(ls -dt istio-*/bin | head -n 1)"
    ISTIOCTL_BIN="$PWD/$ISTIO_DIR/istioctl"
    export PATH="$PWD/$ISTIO_DIR:$PATH"
    echo "istioctl установлен: $("$ISTIOCTL_BIN" version --remote=false)"
fi

ISTIOCTL=("$ISTIOCTL_BIN")
if [ -n "${KUBE_CONTEXT:-}" ]; then
    ISTIOCTL=("$ISTIOCTL_BIN" --context "$KUBE_CONTEXT")
fi

echo ""
echo "[2/14] Установка Istio (профиль demo)..."
"${ISTIOCTL[@]}" install --set profile=demo -y

echo ""
echo "[3/14] Включение sidecar injection для namespace default..."
"${KUBECTL[@]}" label namespace default istio-injection=enabled --overwrite

# --- Сборка Docker-образа ---

echo ""
echo "[4/14] Сборка Docker-образа custom-app..."
if { [ -z "${KUBE_CONTEXT:-}" ] || [ "$KUBE_CONTEXT" = "minikube" ]; } && command -v minikube &> /dev/null && minikube status &> /dev/null; then
    echo "Обнаружен Minikube, используем его Docker daemon..."
    eval $(minikube docker-env)
fi
docker build -t custom-app:latest .

# --- Применение манифестов ---

echo ""
echo "[5/14] Применение ConfigMap..."
"${KUBECTL[@]}" apply -f k8s/configmap.yaml

echo ""
echo "[6/14] Создание тестового Pod..."
"${KUBECTL[@]}" apply -f k8s/pod.yaml

echo ""
echo "[7/14] Создание Deployment (3 реплики)..."
"${KUBECTL[@]}" apply -f k8s/deployment.yaml

echo ""
echo "[8/14] Создание Service..."
"${KUBECTL[@]}" apply -f k8s/service.yaml

echo ""
echo "[9/14] Создание DaemonSet (log-agent)..."
"${KUBECTL[@]}" apply -f k8s/daemonset.yaml

echo ""
echo "[10/14] Создание StatefulSet (log-storage)..."
"${KUBECTL[@]}" apply -f k8s/statefulset.yaml

echo ""
echo "[11/14] Создание CronJob (log-archiver)..."
"${KUBECTL[@]}" apply -f k8s/cronjob.yaml

# --- Istio маршрутизация ---

echo ""
echo "[12/14] Применение Istio конфигурации (Gateway, VirtualService, DestinationRule)..."
"${KUBECTL[@]}" apply -f k8s/gateway.yaml
"${KUBECTL[@]}" apply -f k8s/virtualservice.yaml
"${KUBECTL[@]}" apply -f k8s/destinationrule.yaml

echo ""
echo "[13/14] Применение EnvoyFilter (fault injection на sidecar inbound)..."
"${KUBECTL[@]}" apply -f k8s/envoyfilter.yaml

echo ""
echo "[14/14] Развёртывание Prometheus monitoring..."
"${KUBECTL[@]}" apply -f k8s/prometheus.yaml

# --- Ожидание готовности ---

echo ""
echo "=== Ожидание готовности компонентов ==="

echo "Ожидание Istio ingress gateway..."
"${KUBECTL[@]}" wait --for=condition=Ready pods -l istio=ingressgateway -n istio-system --timeout=120s

echo "Ожидание тестового Pod..."
"${KUBECTL[@]}" wait --for=condition=Ready pod/custom-app-pod --timeout=120s

echo "Ожидание Deployment custom-app..."
"${KUBECTL[@]}" rollout status deployment/custom-app --timeout=120s

echo "Ожидание DaemonSet log-agent..."
"${KUBECTL[@]}" rollout status daemonset/log-agent --timeout=120s

echo "Ожидание StatefulSet log-storage..."
"${KUBECTL[@]}" rollout status statefulset/log-storage --timeout=120s

echo "Ожидание Prometheus..."
"${KUBECTL[@]}" rollout status deployment/prometheus -n monitoring --timeout=120s

# --- Итоги ---

echo ""
echo "=== Развёртывание завершено ==="
echo ""
"${KUBECTL[@]}" get pods
echo ""
"${KUBECTL[@]}" get svc
echo ""
echo "--- Prometheus resources ---"
"${KUBECTL[@]}" get pods -n monitoring
echo ""
"${KUBECTL[@]}" get svc -n monitoring
echo ""
"${KUBECTL[@]}" get cronjob
echo ""
echo "--- Istio ресурсы ---"
"${KUBECTL[@]}" get gateway
"${KUBECTL[@]}" get virtualservice
"${KUBECTL[@]}" get destinationrule
"${KUBECTL[@]}" get envoyfilter
echo ""
echo "--- Проверка ---"
echo ""
echo "Для Minikube с Docker-драйвером используйте port-forward:"
echo "  kubectl port-forward -n istio-system svc/istio-ingressgateway 8080:80"
echo ""
echo "Затем проверьте:"
echo "  1. Главная:         curl http://localhost:8080/"
echo "  2. Статус:          curl http://localhost:8080/status"
echo "  3. Прочитать логи:  curl http://localhost:8080/logs"
echo "  4. Записать лог:    curl -X POST http://localhost:8080/log -H 'Content-Type: application/json' -d '{\"message\": \"test\"}'"
echo "     (ожидается HTTP 504 через ~3 сек — fault delay 2с + timeout 1с + retries)"
echo "  5. 404 catch-all:   curl http://localhost:8080/wrong"
echo "  6. Логи агента:     kubectl logs \$(kubectl get pods -l app=log-agent -o jsonpath='{.items[0].metadata.name}')"
echo ""
echo "--- Prometheus ---"
echo "Откройте Prometheus через port-forward:"
echo "  kubectl port-forward -n monitoring svc/prometheus 9090:9090"
echo ""
echo "PromQL для проверки Istio и Flask-метрик:"
echo "  istio_requests_total"
echo "  istio_request_duration_milliseconds_count"
echo "  custom_app_log_requests_total"
echo "  rate(custom_app_log_request_duration_seconds_sum[5m]) / rate(custom_app_log_request_duration_seconds_count[5m])"
