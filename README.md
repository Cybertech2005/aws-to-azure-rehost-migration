# soc-alert-queue-demo

A minimal producer/consumer demo built on Azure Queue Storage, modeled after
how real SOC alert triage works: something detects a threat, the alert waits
in a queue, and a security analyst picks it up and processes it in order.

## What it demonstrates

- **`producer.py`** — sends realistic, SOC-style alerts into an Azure Queue.
  Each alert includes a custom ID, the detecting vendor, severity, and a
  MITRE ATT&CK technique ID — the same structure a real SIEM alert would have.
- **`consumer.py`** — reads alerts off the queue in order (FIFO), prints them,
  and deletes them once processed, simulating an analyst triaging a queue.

## Why Azure Queue Storage

Queue Storage decouples the producer (whatever raises the alert) from the
consumer (whoever processes it) — neither has to be online at the same
moment. If the consumer is down, alerts wait safely in the queue instead of
being lost. This is the same asynchronous pattern used in real detection
pipelines, just demonstrated at small scale.

## Setup

1. Install dependencies:
   ```
   pip install -r requirements.txt
   ```

2. Set your Azure Storage connection string as an environment variable
   (never hardcode it, never commit it):
   ```
   export AZURE_STORAGE_CONNECTION_STRING="your-connection-string-here"
   ```

3. Run the producer to send alerts:
   ```
   python3 producer.py
   ```

4. Run the consumer to process them:
   ```
   python3 consumer.py
   ```

## Security note

This demo uses a full account connection string for simplicity. In a
production setting, a Queue-scoped SAS token (least privilege) would be
used instead, so a leaked credential couldn't reach other services in the
same storage account.
