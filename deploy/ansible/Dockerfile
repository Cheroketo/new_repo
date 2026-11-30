FROM python:3.12-slim

RUN pip install --no-cache-dir ansible-core==2.20.11 requests
RUN ansible-galaxy collection install community.docker
WORKDIR /work
