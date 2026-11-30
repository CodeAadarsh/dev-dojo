# Challenge: gRPC Bidirectional Stream

## Objective

The scaffold defines a `counter.proto` with a bidirectional streaming RPC `Count`. The client sends a stream of integers; the server accumulates them and replies with a running total after each received value. Implement the server handler and the client, then make the integration test pass.

## Proto Contract

```
service CounterService {
    rpc Count(stream CountRequest) returns (stream CountResponse);
}

message CountRequest  { int64 value = 1; }
message CountResponse { int64 running_total = 1; }
```

## Expected Behavior

Client sends: `[1, 2, 3, 4, 5]`
Server replies after each: `[1, 3, 6, 10, 15]`

The integration test spins up a real tonic server on a random port, connects a client, runs the bidirectional stream, and asserts the final total is 15.

## Setup

```bash
bash ~/.kube-dojo-work/rust-cloud-native/06-grpc-bidirectional-stream/setup.sh
```

## Verification

```bash
bash verify.sh
```
