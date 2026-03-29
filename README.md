# Распределённая система логирования и хранения с резервным копированием

Kubernetes-проект с веб-приложением (Flask API), системой сбора логов (DaemonSet) и автоматическим архивированием (CronJob).

## Компоненты

| Компонент | Описание |
|-----------|----------|
| **Flask API** | REST-приложение с эндпоинтами `/`, `/status`, `/log`, `/logs` |
| **ConfigMap** | Конфигурация приложения (порт, уровень логирования, заголовок) |
| **Pod** | Тестовый под с `emptyDir` для логов |
| **Deployment** | 3 реплики приложения с `hostPath` для логов |
| **Service** | ClusterIP-сервис для балансировки нагрузки |
| **DaemonSet** | Log-agent на каждом узле, собирает логи из `hostPath` |
| **StatefulSet** | Log-storage — хранилище логов с архивированием |
| **CronJob** | Архивирование логов каждые 10 минут через HTTP API |

## Требования

- Docker
- Kubernetes кластер (Minikube / kind / k3s)
- kubectl

## Запуск

```bash
bash deploy.sh
```

## Проверка

```bash
# Проброс портов
kubectl port-forward svc/custom-app-service 8080:80

# Главная страница
curl http://localhost:8080/

# Статус
curl http://localhost:8080/status

# Записать лог
curl -X POST http://localhost:8080/log \
  -H 'Content-Type: application/json' \
  -d '{"message": "test"}'

# Прочитать логи
curl http://localhost:8080/logs

# Логи DaemonSet агента
kubectl logs $(kubectl get pods -l app=log-agent -o jsonpath='{.items[0].metadata.name}')

# Проверить CronJob
kubectl get cronjob log-archiver
```

## Структура проекта

```
├── app/
│   ├── main.py              # Flask-приложение
│   └── requirements.txt     # Зависимости
├── Dockerfile               # Образ приложения
├── k8s/
│   ├── configmap.yaml       # ConfigMap
│   ├── pod.yaml             # Тестовый Pod
│   ├── deployment.yaml      # Deployment (3 реплики)
│   ├── service.yaml         # ClusterIP Service
│   ├── daemonset.yaml       # DaemonSet log-agent
│   ├── statefulset.yaml     # StatefulSet log-storage
│   └── cronjob.yaml         # CronJob log-archiver
├── deploy.sh                # Скрипт развёртывания
└── README.md
```
