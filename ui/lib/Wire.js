.pragma library

// One JSON object per line, both directions.

function request(id, method, params) {
  return JSON.stringify({
    jsonrpc: "2.0",
    id: String(id),
    method: String(method),
    params: params || {}
  }) + "\n"
}

function parse(line) {
  try {
    var value = JSON.parse(String(line))
    if (!value || typeof value !== "object" || Array.isArray(value)) return null
    return value
  } catch (e) {
    return null
  }
}
