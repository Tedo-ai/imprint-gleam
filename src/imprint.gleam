// Imprint SDK for Gleam
//
// A lightweight tracing SDK that sends spans to the Imprint observability platform.
//
// ## Installation
//
// ```sh
// gleam add imprint
// ```
//
// ## Usage
//
// ```gleam
// import imprint
//
// pub fn main() {
//   let cfg = imprint.load_config()
//
//   // Start a span
//   let span = imprint.start_span(cfg, "my-operation", imprint.Server)
//
//   // ... do work ...
//
//   // Finish and send the span
//   let span = imprint.finish_span(span)
//   let _ = imprint.send_span(span, cfg)
// }
// ```
//
// ## Configuration
//
// Set these environment variables:
// - `IMPRINT_API_KEY` (required) - Your Imprint API key
// - `IMPRINT_INGEST_URL` (optional) - Defaults to https://api.imprint.cloud/v1/spans
// - `IMPRINT_SERVICE_NAME` (optional) - Your service name
// - `IMPRINT_NAMESPACE` (optional) - Namespace for grouping spans

import gleam/crypto
import gleam/erlang/atom
import gleam/http
import gleam/http/request
import gleam/httpc
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import envoy

// -----------------------------------------------------------------------------
// Types
// -----------------------------------------------------------------------------

/// Configuration for the Imprint SDK
pub type Config {
  Config(
    api_key: String,
    ingest_url: String,
    service_name: String,
    namespace: String,
    enabled: Bool,
  )
}

/// Span kind - what type of operation this span represents
pub type SpanKind {
  /// Server-side handling of an incoming request
  Server
  /// Client-side outgoing request
  Client
  /// Internal operation (not a request boundary)
  Internal
}

/// A trace span representing a unit of work
pub type Span {
  Span(
    trace_id: String,
    span_id: String,
    parent_id: Option(String),
    name: String,
    kind: SpanKind,
    start_time_ns: Int,
    duration_ns: Int,
    attributes: List(#(String, String)),
    service_name: String,
    namespace: String,
    finished: Bool,
  )
}

/// Error types for Imprint operations
pub type ImprintError {
  ConfigError(String)
  SendError(String)
  NetworkError(String)
}

// -----------------------------------------------------------------------------
// Configuration
// -----------------------------------------------------------------------------

/// Load Imprint configuration from environment variables
pub fn load_config() -> Config {
  let api_key = case envoy.get("IMPRINT_API_KEY") {
    Ok(key) -> key
    Error(_) -> ""
  }

  let ingest_url = case envoy.get("IMPRINT_INGEST_URL") {
    Ok(url) -> url
    Error(_) -> "https://api.imprint.cloud/v1/spans"
  }

  let service_name = case envoy.get("IMPRINT_SERVICE_NAME") {
    Ok(name) -> name
    Error(_) -> "gleam-app"
  }

  let namespace = case envoy.get("IMPRINT_NAMESPACE") {
    Ok(ns) -> ns
    Error(_) -> "default"
  }

  let enabled = api_key != ""

  Config(
    api_key: api_key,
    ingest_url: ingest_url,
    service_name: service_name,
    namespace: namespace,
    enabled: enabled,
  )
}

/// Create a custom configuration
pub fn new_config(
  api_key: String,
  service_name: String,
  namespace: String,
) -> Config {
  Config(
    api_key: api_key,
    ingest_url: "https://api.imprint.cloud/v1/spans",
    service_name: service_name,
    namespace: namespace,
    enabled: api_key != "",
  )
}

/// Check if Imprint is enabled (has API key configured)
pub fn is_enabled(cfg: Config) -> Bool {
  cfg.enabled
}

// -----------------------------------------------------------------------------
// ID Generation
// -----------------------------------------------------------------------------

/// Generate a random 32-character hex trace ID
pub fn generate_trace_id() -> String {
  crypto.strong_random_bytes(16)
  |> bytes_to_hex
}

/// Generate a random 16-character hex span ID
pub fn generate_span_id() -> String {
  crypto.strong_random_bytes(8)
  |> bytes_to_hex
}

// Hex encoding helpers
fn bytes_to_hex(bytes: BitArray) -> String {
  do_bytes_to_hex(bytes, "")
}

fn do_bytes_to_hex(bytes: BitArray, acc: String) -> String {
  case bytes {
    <<byte:int, rest:bits>> -> {
      let hex = int_to_hex(byte)
      do_bytes_to_hex(rest, acc <> hex)
    }
    _ -> acc
  }
}

fn int_to_hex(n: Int) -> String {
  let high = n / 16
  let low = n % 16
  hex_digit(high) <> hex_digit(low)
}

fn hex_digit(n: Int) -> String {
  case n {
    0 -> "0"
    1 -> "1"
    2 -> "2"
    3 -> "3"
    4 -> "4"
    5 -> "5"
    6 -> "6"
    7 -> "7"
    8 -> "8"
    9 -> "9"
    10 -> "a"
    11 -> "b"
    12 -> "c"
    13 -> "d"
    14 -> "e"
    15 -> "f"
    _ -> "0"
  }
}

// -----------------------------------------------------------------------------
// Time
// -----------------------------------------------------------------------------

/// Get current time in nanoseconds since Unix epoch
@external(erlang, "erlang", "system_time")
fn erlang_system_time(unit: atom.Atom) -> Int

pub fn now_ns() -> Int {
  erlang_system_time(atom.create("nanosecond"))
}

// -----------------------------------------------------------------------------
// Span Operations
// -----------------------------------------------------------------------------

/// Start a new span
pub fn start_span(cfg: Config, name: String, kind: SpanKind) -> Span {
  Span(
    trace_id: generate_trace_id(),
    span_id: generate_span_id(),
    parent_id: None,
    name: name,
    kind: kind,
    start_time_ns: now_ns(),
    duration_ns: 0,
    attributes: [],
    service_name: cfg.service_name,
    namespace: cfg.namespace,
    finished: False,
  )
}

/// Start a child span with parent context
pub fn start_child_span(
  parent: Span,
  cfg: Config,
  name: String,
  kind: SpanKind,
) -> Span {
  Span(
    trace_id: parent.trace_id,
    span_id: generate_span_id(),
    parent_id: Some(parent.span_id),
    name: name,
    kind: kind,
    start_time_ns: now_ns(),
    duration_ns: 0,
    attributes: [],
    service_name: cfg.service_name,
    namespace: cfg.namespace,
    finished: False,
  )
}

/// Start a span with a specific trace ID (for distributed tracing)
pub fn start_span_with_trace(
  cfg: Config,
  trace_id: String,
  parent_id: Option(String),
  name: String,
  kind: SpanKind,
) -> Span {
  Span(
    trace_id: trace_id,
    span_id: generate_span_id(),
    parent_id: parent_id,
    name: name,
    kind: kind,
    start_time_ns: now_ns(),
    duration_ns: 0,
    attributes: [],
    service_name: cfg.service_name,
    namespace: cfg.namespace,
    finished: False,
  )
}

/// Add an attribute to a span
pub fn add_attribute(span: Span, key: String, value: String) -> Span {
  Span(..span, attributes: [#(key, value), ..span.attributes])
}

/// Add multiple attributes to a span
pub fn add_attributes(span: Span, attrs: List(#(String, String))) -> Span {
  Span(..span, attributes: list.append(attrs, span.attributes))
}

/// Finish a span (calculates duration)
pub fn finish_span(span: Span) -> Span {
  let end_time = now_ns()
  let duration = end_time - span.start_time_ns
  Span(..span, duration_ns: duration, finished: True)
}

// -----------------------------------------------------------------------------
// Span Serialization
// -----------------------------------------------------------------------------

fn kind_to_string(kind: SpanKind) -> String {
  case kind {
    Server -> "server"
    Client -> "client"
    Internal -> "internal"
  }
}

/// Convert span to JSON (matching imprint-go format)
pub fn span_to_json(span: Span) -> json.Json {
  let attrs_json = span.attributes
    |> list.map(fn(attr) { #(attr.0, json.string(attr.1)) })
    |> json.object

  let start_time_iso = ns_to_iso8601(span.start_time_ns)

  json.object([
    #("trace_id", json.string(span.trace_id)),
    #("span_id", json.string(span.span_id)),
    #("parent_id", case span.parent_id {
      Some(id) -> json.string(id)
      None -> json.null()
    }),
    #("namespace", json.string(span.namespace)),
    #("name", json.string(span.name)),
    #("kind", json.string(kind_to_string(span.kind))),
    #("start_time", json.string(start_time_iso)),
    #("duration_ns", json.int(span.duration_ns)),
    #("status_code", json.int(0)),
    #("attributes", attrs_json),
  ])
}

fn ns_to_iso8601(ns: Int) -> String {
  let seconds = ns / 1_000_000_000
  let nanos = ns % 1_000_000_000
  let datetime = seconds_to_datetime(seconds)
  format_datetime(datetime, nanos)
}

@external(erlang, "calendar", "gregorian_seconds_to_datetime")
fn gregorian_to_datetime(seconds: Int) -> #(#(Int, Int, Int), #(Int, Int, Int))

fn seconds_to_datetime(unix_seconds: Int) -> #(#(Int, Int, Int), #(Int, Int, Int)) {
  let gregorian_seconds = unix_seconds + 62_167_219_200
  gregorian_to_datetime(gregorian_seconds)
}

fn format_datetime(dt: #(#(Int, Int, Int), #(Int, Int, Int)), nanos: Int) -> String {
  let #(#(year, month, day), #(hour, minute, second)) = dt
  pad4(year) <> "-" <> pad2(month) <> "-" <> pad2(day) <> "T" <>
  pad2(hour) <> ":" <> pad2(minute) <> ":" <> pad2(second) <> "." <>
  pad9(nanos) <> "Z"
}

fn pad2(n: Int) -> String {
  case n < 10 {
    True -> "0" <> int.to_string(n)
    False -> int.to_string(n)
  }
}

fn pad4(n: Int) -> String {
  case n {
    _ if n < 10 -> "000" <> int.to_string(n)
    _ if n < 100 -> "00" <> int.to_string(n)
    _ if n < 1000 -> "0" <> int.to_string(n)
    _ -> int.to_string(n)
  }
}

fn pad9(n: Int) -> String {
  let s = int.to_string(n)
  let len = string.length(s)
  case len {
    1 -> "00000000" <> s
    2 -> "0000000" <> s
    3 -> "000000" <> s
    4 -> "00000" <> s
    5 -> "0000" <> s
    6 -> "000" <> s
    7 -> "00" <> s
    8 -> "0" <> s
    _ -> s
  }
}

// -----------------------------------------------------------------------------
// Sending Spans
// -----------------------------------------------------------------------------

/// Send a single span to Imprint
pub fn send_span(span: Span, cfg: Config) -> Result(Nil, ImprintError) {
  send_spans([span], cfg)
}

/// Send multiple spans to Imprint
pub fn send_spans(spans: List(Span), cfg: Config) -> Result(Nil, ImprintError) {
  case cfg.enabled {
    False -> Ok(Nil)
    True -> do_send_spans(spans, cfg)
  }
}

fn do_send_spans(spans: List(Span), cfg: Config) -> Result(Nil, ImprintError) {
  let body = json.array(spans, span_to_json)
    |> json.to_string

  case request.to(cfg.ingest_url) {
    Ok(req) -> {
      let req = request.set_method(req, http.Post)
        |> request.set_body(body)
        |> request.set_header("Content-Type", "application/json")
        |> request.set_header("Authorization", "Bearer " <> cfg.api_key)

      case httpc.send(req) {
        Ok(resp) -> {
          case resp.status {
            200 | 201 | 202 -> Ok(Nil)
            _ -> Error(SendError("Imprint returned status " <> int.to_string(resp.status) <> ": " <> resp.body))
          }
        }
        Error(e) -> Error(NetworkError("Failed to send spans: " <> string.inspect(e)))
      }
    }
    Error(_) -> Error(ConfigError("Invalid ingest URL: " <> cfg.ingest_url))
  }
}

// -----------------------------------------------------------------------------
// W3C Trace Context
// -----------------------------------------------------------------------------

/// Parse W3C traceparent header
/// Format: 00-{trace_id}-{parent_id}-{flags}
pub fn parse_traceparent(header: String) -> Result(#(String, String), Nil) {
  case string.split(header, "-") {
    [_version, trace_id, parent_id, _flags] -> {
      case string.length(trace_id), string.length(parent_id) {
        32, 16 -> Ok(#(trace_id, parent_id))
        _, _ -> Error(Nil)
      }
    }
    _ -> Error(Nil)
  }
}

/// Generate W3C traceparent header for a span
pub fn generate_traceparent(span: Span) -> String {
  "00-" <> span.trace_id <> "-" <> span.span_id <> "-01"
}

// -----------------------------------------------------------------------------
// HTTP Request Tracing Helper
// -----------------------------------------------------------------------------

/// Create a span for an HTTP request
pub fn span_for_request(
  cfg: Config,
  method: String,
  path: String,
  traceparent: Option(String),
) -> Span {
  let #(trace_id, parent_id) = case traceparent {
    Some(tp) -> {
      case parse_traceparent(tp) {
        Ok(#(tid, pid)) -> #(tid, Some(pid))
        Error(_) -> #(generate_trace_id(), None)
      }
    }
    None -> #(generate_trace_id(), None)
  }

  let name = method <> " " <> path

  Span(
    trace_id: trace_id,
    span_id: generate_span_id(),
    parent_id: parent_id,
    name: name,
    kind: Server,
    start_time_ns: now_ns(),
    duration_ns: 0,
    attributes: [
      #("http.method", method),
      #("http.route", path),
    ],
    service_name: cfg.service_name,
    namespace: cfg.namespace,
    finished: False,
  )
}

/// Finish an HTTP span with status code
pub fn finish_http_span(span: Span, status_code: Int) -> Span {
  span
  |> add_attribute("http.status_code", int.to_string(status_code))
  |> finish_span
}
