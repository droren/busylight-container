FROM python:3.12-slim

ENV PIP_NO_CACHE_DIR=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH=/home/appuser/.local/bin:$PATH

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
       libusb-1.0-0 \
       libhidapi-hidraw0 \
       libhidapi-libusb0 \
       ca-certificates \
    && rm -rf /var/lib/apt/lists/*

RUN useradd -m -u 1000 appuser
USER appuser
WORKDIR /home/appuser

RUN python -m pip install --upgrade pip \
    && pip install "busylight-for-humans[webapi]"

ENTRYPOINT ["busylight"]
CMD ["--help"]
