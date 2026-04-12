#!/bin/bash
set -e

echo "=== Развёртывание распределённой системы логирования с Istio ==="

# --- Установка Istio ---

echo ""
echo "[1/13] Проверка и установка istioctl..."
if ! command -v istioctl &> /dev/null; then
    echo "istioctl не найден, скачиваю..."
    curl -L https://istio.io/downloadIstio | sh -
    export PATH="$(ls -d istio-*/bin):$PATH"
    echo "istioctl установлен: $(istioctl version --remote=false)"
else
    echo "istioctl найден: $(istioctl version --remote=false)"
fi

echo ""
echo "[2/13] Установка Istio (профиль demo)..."
istioctl install --set profile=demo -y

echo ""
echo "[3/13] Включение sidecar injection для namespace default..."
kubectl label namespace default istio-injection=enabled --overwrite

# --- Сборка Docker-образа ---

echo ""
echo "[4/13] Сборка Docker-образа custom-app..."
if command -v minikube &> /dev/null && minikube status &> /dev/null; then
    echo "Обнаружен Minikube, используем его Docker daemon..."
    eval $(minikube docker-env)
fi
docker build -t custom-app:latest .

# --- Применение манифестов ---

echo ""
echo "[5/13] Применение ConfigMap..."
kubectl apply -f k8s/configmap.yaml

echo ""
echo "[6/13] Создание тестового Pod..."
kubectl apply -f k8s/pod.yaml

echo ""
echo "[7/13] Создание Deployment (3 реплики)..."
kubectl apply -f k8s/deployment.yaml

echo ""
echo "[8/13] Создание Service..."
kubectl apply -f k8s/service.yaml

echo ""
echo "[9/13] Создание DaemonSet (log-agent)..."
kubectl apply -f k8s/daemonset.yaml

echo ""
echo "[10/13] Создание StatefulSet (log-storage)..."
kubectl apply -f k8s/statefulset.yaml

echo ""
echo "[11/13] Создание CronJob (log-archiver)..."
kubectl apply -f k8s/cronjob.yaml

# --- Istio маршрутизация ---

echo ""
echo "[12/13] Применение Istio конфигурации (Gateway, VirtualService, DestinationRule)..."
kubectl apply -f k8s/gateway.yaml
kubectl apply -f k8s/virtualservice.yaml
kubectl apply -f k8s/destinationrule.yaml

echo ""
echo "[13/13] Применение EnvoyFilter (fault injection на sidecar inbound)..."
kubectl apply -f k8s/envoyfilter.yaml

# --- Ожидание готовности ---

echo ""
echo "=== Ожидание готовности компонентов ==="

echo "Ожидание Istio ingress gateway..."
kubectl wait --for=condition=Ready pods -l istio=ingressgateway -n istio-system --timeout=120s

echo "Ожидание тестового Pod..."
kubectl wait --for=condition=Ready pod/custom-app-pod --timeout=120s

echo "Ожидание Deployment custom-app..."
kubectl rollout status deployment/custom-app --timeout=120s

echo "Ожидание DaemonSet log-agent..."
kubectl rollout status daemonset/log-agent --timeout=120s

echo "Ожидание StatefulSet log-storage..."
kubectl rollout status statefulset/log-storage --timeout=120s

# --- Итоги ---

echo ""
echo "=== Развёртывание завершено ==="
echo ""
kubectl get pods
echo ""
kubectl get svc
echo ""
kubectl get cronjob
echo ""
echo "--- Istio ресурсы ---"
kubectl get gateway
kubectl get virtualservice
kubectl get destinationrule
kubectl get envoyfilter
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
