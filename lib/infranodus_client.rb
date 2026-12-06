# frozen_string_literal: true

# Low-level client for the InfraNodus REST API.
# Mirrors ExaClient: HTTPX, bearer auth, raise_for_status.
# Get an API token at https://infranodus.com/api-access and set INFRANODUS_API_KEY.
#
# Shared by Infranodus::GapDetector (ephemeral gap analysis) and
# Insight::InfranodusNote (insight saving). Graph persistence is opt-in:
# graph_and_statements passes doNotSave unless save: true is given.
class InfranodusClient
  class Error < StandardError; end

  BASE_URL = "https://infranodus.com/api/v1"
  DEFAULT_GRAPH_NAME = "entailment-insights"
  MISSING_GRAPH = /select an existing graph|was not found in your account/i

  def initialize(api_key: ENV.fetch("INFRANODUS_API_KEY", nil), base_url: ENV.fetch("INFRANODUS_BASE_URL", BASE_URL))
    @api_key = api_key.presence
    @base_url = base_url.to_s.chomp("/")
  end

  def configured?
    @api_key.present?
  end

  def self.graph_name
    ENV["INFRANODUS_GRAPH_NAME"].presence || DEFAULT_GRAPH_NAME
  end

  # POST /graphAndStatements -> graph + extendedGraphSummary
  # (contentGaps, mainTopicNames, topInfluentialNodes, diversityStatistics).
  # Pass save: true to persist statements on the named graph; otherwise the
  # analysis is ephemeral.
  def graph_and_statements(name: self.class.graph_name, text: nil, statements: nil, categories: nil,
                           timestamps: nil, context_type: nil, ai_topics: true, save: false,
                           include_statements: false, include_graph: false)
    json = { name:, aiTopics: ai_topics }
    json[:text] = text if text.present?
    json[:statements] = statements if statements
    json[:categories] = categories if categories
    json[:timestamps] = timestamps if timestamps
    json[:contextType] = context_type if context_type.present?

    post("graphAndStatements", json:, params: {
           doNotSave: (!save).to_s,
           addStats: "false",
           includeStatements: include_statements.to_s,
           includeGraph: include_graph.to_s,
           includeGraphSummary: "false"
         })
  end

  # Empty only when the graph does not exist yet, which is the normal
  # first-save path. Any other failure propagates: answering "no statements"
  # on a transient error would make a re-save create a duplicate.
  def statements_for(name:)
    extract_statements(graph_and_statements(name:, ai_topics: false, include_statements: true))
  rescue Error => e
    raise unless e.message.match?(MISSING_GRAPH)

    []
  end

  def update_statements(name:, edits:)
    post("updateStatements", json: { name:, edits:, dryRun: false })
  end

  private

  def post(path, json:, params: nil)
    raise Error, "InfraNodus is not configured" unless configured?

    uri = URI.join("#{@base_url}/", path)
    request = { json:, headers: }
    request[:params] = params if params
    payload = HTTPX.post(uri, **request).raise_for_status.json

    raise Error, payload["error"].to_s if payload.is_a?(Hash) && payload["error"].present?

    payload
  end

  def extract_statements(raw)
    Array(raw&.dig("entriesAndGraphOfContext", "statements") || raw&.[]("statements"))
  end

  def headers
    {
      "Authorization" => "Bearer #{@api_key}",
      "Content-Type" => "application/json"
    }
  end
end
