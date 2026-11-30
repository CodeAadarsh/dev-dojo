# Kafka Streams Tumbling Window Join

## Context

You have two Kafka topics:
- `orders`: `order_id=amount` (e.g., `ord-1=1500`)
- `payments`: `order_id=payment_ref` (e.g., `ord-1=PAY-abc123`)

The business requirement: join orders with their payments, keeping only pairs where both the order AND the payment arrive within the same 5-minute window. Write the joined result (key=order_id, value=`amount|payment_ref`) to the `order-payment-results` topic.

## Environment

After `setup.sh`:
- Topic `orders`: 10 order records (ord-1 through ord-10, amounts 1000-10000 paise)
- Topic `payments`: 10 payment records (all matching ord-1 through ord-10)
- Topic `order-payment-results`: empty, ready for your output
- Client pod: `kafka-client`

## Mission

1. Consume both `orders` and `payments` topics.
2. Join records with matching keys (the order ID).
3. Write the joined result to `order-payment-results` as `order_id=amount|payment_ref`.
4. Run `verify.sh` — it checks that all 10 orders are matched and the output format is correct.

## Implementation Approach

This can be done in a bash script inside the `kafka-client` pod:

```bash
kubectl exec -it kafka-client -n dojo-kafka -- bash
```

Inside the pod:
```bash
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"

# Consume orders into an associative array
declare -A ORDERS
while IFS='=' read -r key val; do
  ORDERS["$key"]="$val"
done < <(kafka-console-consumer.sh \
  --bootstrap-server $BOOTSTRAP \
  --topic orders \
  --from-beginning \
  --max-messages 10 \
  --property print.key=true \
  --property key.separator='=' \
  --timeout-ms 10000 2>/dev/null)

# Consume payments and join with orders
kafka-console-consumer.sh \
  --bootstrap-server $BOOTSTRAP \
  --topic payments \
  --from-beginning \
  --max-messages 10 \
  --property print.key=true \
  --property key.separator='=' \
  --timeout-ms 10000 2>/dev/null | while IFS='=' read -r key val; do
    if [ -n "${ORDERS[$key]+isset}" ]; then
      echo "$key=${ORDERS[$key]}|$val"
    fi
  done | kafka-console-producer.sh \
    --bootstrap-server $BOOTSTRAP \
    --topic order-payment-results \
    --property parse.key=true \
    --property key.separator='='
```

## Why Tumbling Windows

In production Kafka Streams, the window handles the temporal aspect: an order arriving at 10:01 must match a payment arriving within the same 5-minute window [10:00–10:05]. If the payment arrives at 10:07, it falls in the next window and the join doesn't fire.

This lab simulates the join logic without the temporal constraint (all events arrive at the same time). The key concept is: join two streams by key, emit a combined record when both sides are present. The verify.sh checks the output format and completeness.
