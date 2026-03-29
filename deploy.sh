#!/bin/bash
set -e

echo "=== Развёртывание распределённой системы логирования ==="

# Сборка Docker-образа
echo ""
echo "[1/8] Сборка Docker-образа custom-app..."
if command -v minikube &> /dev/null && minikube status &> /dev/null; then
    echo "Обнаружен Minikube, используем его Docker daemon..."
    eval $(minikube docker-env)
fi
docker build -t custom-app:latest .

# Применение ConfigMap
echo ""
echo "[2/8] Применение ConfigMap..."
kubectl apply -f k8s/configmap.yaml

# Применение Pod для начального теста
echo ""
echo "[3/8] Создание тестового Pod..."
kubectl apply -f k8s/pod.yaml

# Применение Deployment
echo ""
echo "[4/8] Создание Deployment (3 реплики)..."
kubectl apply -f k8s/deployment.yaml

# Применение Service
echo ""
echo "[5/8] Создание Service..."
kubectl apply -f k8s/service.yaml

# Применение DaemonSet
echo ""
echo "[6/8] Создание DaemonSet (log-agent)..."
kubectl apply -f k8s/daemonset.yaml

# Применение StatefulSet
echo ""
echo "[7/8] Создание StatefulSet (log-storage)..."
kubectl apply -f k8s/statefulset.yaml

# Применение CronJob
echo ""
echo "[8/8] Создание CronJob (log-archiver)..."
kubectl apply -f k8s/cronjob.yaml

# Ожидание готовности
echo ""
echo "=== Ожидание готовности компонентов ==="

echo "Ожидание тестового Pod..."
kubectl wait --for=condition=Ready pod/custom-app-pod --timeout=120s

echo "Ожидание Deployment custom-app..."
kubectl rollout status deployment/custom-app --timeout=120s

echo "Ожидание DaemonSet log-agent..."
kubectl rollout status daemonset/log-agent --timeout=120s

echo "Ожидание StatefulSet log-storage..."
kubectl rollout status statefulset/log-storage --timeout=120s

echo ""
echo "=== Развёртывание завершено ==="
echo ""
kubectl get pods
echo ""
kubectl get svc
echo ""
kubectl get cronjob
echo ""
echo "--- Проверка ---"
echo "1. Проброс портов:  kubectl port-forward svc/custom-app-service 8080:80"
echo "2. Главная:         curl http://localhost:8080/"
echo "3. Статус:          curl http://localhost:8080/status"
echo "4. Записать лог:    curl -X POST http://localhost:8080/log -H 'Content-Type: application/json' -d '{\"message\": \"test\"}'"
echo "5. Прочитать логи:  curl http://localhost:8080/logs"
echo "6. Логи агента:     kubectl logs \$(kubectl get pods -l app=log-agent -o jsonpath='{.items[0].metadata.name}')"
