# imprint-gleam

Gleam SDK for the [Imprint](https://imprint.cloud) observability platform.

## Installation

```sh
gleam add imprint
```

## Usage

```gleam
import imprint

pub fn main() {
  // Load config from environment variables
  let cfg = imprint.load_config()

  // Start a span
  let span = imprint.start_span(cfg, "my-operation", imprint.Server)

  // Add attributes
  let span = imprint.add_attribute(span, "user.id", "123")

  // ... do work ...

  // Finish and send the span
  let span = imprint.finish_span(span)
  let _ = imprint.send_span(span, cfg)
}
```

## Configuration

Set these environment variables:

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `IMPRINT_API_KEY` | Yes | - | Your Imprint API key |
| `IMPRINT_INGEST_URL` | No | `https://ingest.imprint.cloud/v1/spans` | Ingest endpoint URL |
| `IMPRINT_SERVICE_NAME` | No | `gleam-app` | Service name for spans |
| `IMPRINT_NAMESPACE` | No | `default` | Namespace for grouping spans |

Or create a config programmatically:

```gleam
let cfg = imprint.new_config(
  api_key: "imp_live_xxx",
  service_name: "my-service",
  namespace: "production",
)
```

## HTTP Request Tracing

For web applications, use the HTTP helper functions:

```gleam
import imprint
import gleam/option.{None, Some}

pub fn handle_request(method: String, path: String, traceparent: option.Option(String)) {
  let cfg = imprint.load_config()

  // Start span with optional traceparent from incoming request
  let span = imprint.span_for_request(cfg, method, path, traceparent)

  // ... handle request ...

  // Finish with status code
  let span = imprint.finish_http_span(span, 200)
  let _ = imprint.send_span(span, cfg)
}
```

## Distributed Tracing

The SDK supports W3C Trace Context for distributed tracing:

```gleam
// Parse incoming traceparent header
case imprint.parse_traceparent("00-trace_id-parent_id-01") {
  Ok(#(trace_id, parent_id)) -> {
    // Continue the trace
    let span = imprint.start_span_with_trace(cfg, trace_id, Some(parent_id), "child-op", imprint.Server)
    // ...
  }
  Error(_) -> {
    // Start a new trace
    let span = imprint.start_span(cfg, "new-trace", imprint.Server)
    // ...
  }
}

// Generate traceparent for outgoing requests
let traceparent = imprint.generate_traceparent(span)
// Add to outgoing request headers
```

## Child Spans

Create child spans to trace nested operations:

```gleam
let parent = imprint.start_span(cfg, "parent-operation", imprint.Server)

// Create a child span
let child = imprint.start_child_span(parent, cfg, "database-query", imprint.Client)
let child = imprint.add_attribute(child, "db.statement", "SELECT * FROM users")
let child = imprint.finish_span(child)
let _ = imprint.send_span(child, cfg)

let parent = imprint.finish_span(parent)
let _ = imprint.send_span(parent, cfg)
```

## License

MIT

## Async Export Rule

Imprint SDKs **must not perform HTTP on the caller (request) thread**. Recording
a span/log/metric is a non-blocking enqueue; reaching `batch_size` signals the
background worker, which owns all export I/O. Buffer overflow drops (backpressure).
Synchronous flush is only allowed at shutdown.

**This SDK:** review — verify the export path is off the caller; see the rule doc.

Full rule + runtime-specific guidance: `imprint-internal/docs/sdk-async-export-rule.md`.
