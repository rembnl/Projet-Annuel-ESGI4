FROM python:3.11-slim
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && \
    apt-get install -y \
    ansible \
    openssh-client \
    stress && \
    apt-get clean

WORKDIR /app

COPY requirements.txt .

RUN pip install --upgrade pip==26.1.2 > /dev/null 2>&1 || pip install --upgrade pip
RUN pip install --no-cache-dir --root-user-action=ignore -r requirements.txt

COPY . .

EXPOSE 5000

CMD ["python", "app.py"]
