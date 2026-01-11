import gleeunit
import gleeunit/should
import imprint
import gleam/option.{None, Some}
import gleam/string

pub fn main() {
  gleeunit.main()
}

pub fn generate_trace_id_test() {
  let id = imprint.generate_trace_id()
  string.length(id) |> should.equal(32)
}

pub fn generate_span_id_test() {
  let id = imprint.generate_span_id()
  string.length(id) |> should.equal(16)
}

pub fn parse_traceparent_valid_test() {
  let result = imprint.parse_traceparent("00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01")
  result |> should.be_ok
  let assert Ok(#(trace_id, parent_id)) = result
  trace_id |> should.equal("0af7651916cd43dd8448eb211c80319c")
  parent_id |> should.equal("b7ad6b7169203331")
}

pub fn parse_traceparent_invalid_test() {
  let result = imprint.parse_traceparent("invalid")
  result |> should.be_error
}

pub fn generate_traceparent_test() {
  let cfg = imprint.new_config("test", "test-service", "test")
  let span = imprint.start_span(cfg, "test", imprint.Server)
  let traceparent = imprint.generate_traceparent(span)

  // Should start with "00-"
  string.starts_with(traceparent, "00-") |> should.be_true

  // Should end with "-01"
  string.ends_with(traceparent, "-01") |> should.be_true
}

pub fn start_span_test() {
  let cfg = imprint.new_config("test", "test-service", "test-ns")
  let span = imprint.start_span(cfg, "test-operation", imprint.Server)

  span.name |> should.equal("test-operation")
  span.service_name |> should.equal("test-service")
  span.namespace |> should.equal("test-ns")
  span.parent_id |> should.equal(None)
  span.finished |> should.be_false
}

pub fn start_child_span_test() {
  let cfg = imprint.new_config("test", "test-service", "test-ns")
  let parent = imprint.start_span(cfg, "parent", imprint.Server)
  let child = imprint.start_child_span(parent, cfg, "child", imprint.Client)

  child.trace_id |> should.equal(parent.trace_id)
  child.parent_id |> should.equal(Some(parent.span_id))
}

pub fn add_attribute_test() {
  let cfg = imprint.new_config("test", "test-service", "test")
  let span = imprint.start_span(cfg, "test", imprint.Server)
  let span = imprint.add_attribute(span, "key", "value")

  span.attributes |> should.equal([#("key", "value")])
}

pub fn finish_span_test() {
  let cfg = imprint.new_config("test", "test-service", "test")
  let span = imprint.start_span(cfg, "test", imprint.Server)
  let span = imprint.finish_span(span)

  span.finished |> should.be_true
  // Duration should be positive (took some time)
  { span.duration_ns > 0 } |> should.be_true
}
