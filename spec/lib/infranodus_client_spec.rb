# frozen_string_literal: true

require "rails_helper"

RSpec.describe InfranodusClient do
  def stub_httpx_json(payload)
    response = instance_double(HTTPX::Response)
    allow(response).to receive(:raise_for_status).and_return(response)
    allow(response).to receive(:json).and_return(payload)
    allow(HTTPX).to receive(:post).and_return(response)
  end

  describe "#configured?" do
    it "is false without an API key" do
      expect(described_class.new(api_key: nil)).not_to be_configured
    end

    it "is true with an API key" do
      expect(described_class.new(api_key: "test-token")).to be_configured
    end
  end

  describe ".graph_name" do
    it "defaults to entailment-insights" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("INFRANODUS_GRAPH_NAME").and_return(nil)

      expect(described_class.graph_name).to eq("entailment-insights")
    end

    it "honors INFRANODUS_GRAPH_NAME" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("INFRANODUS_GRAPH_NAME").and_return("custom-graph")

      expect(described_class.graph_name).to eq("custom-graph")
    end
  end

  describe "#graph_and_statements" do
    it "keeps the analysis ephemeral unless save is requested" do
      stub_httpx_json({})

      described_class.new(api_key: "token").graph_and_statements(text: "hello")

      expect(HTTPX).to have_received(:post) do |_uri, **kwargs|
        expect(kwargs[:params][:doNotSave]).to eq("true")
      end
    end

    it "persists statements with categories when save: true" do
      stub_httpx_json({})

      described_class.new(api_key: "token").graph_and_statements(
        name: "entailment-insights",
        statements: ["A statement [entailment:abc]"],
        categories: [["entailment:abc"]],
        timestamps: ["2026-11-07T00:00:00Z"],
        context_type: "MD",
        ai_topics: false,
        save: true
      )

      expect(HTTPX).to have_received(:post) do |_uri, **kwargs|
        expect(kwargs[:params][:doNotSave]).to eq("false")
        expect(kwargs[:json][:statements]).to eq(["A statement [entailment:abc]"])
        expect(kwargs[:json][:categories]).to eq([["entailment:abc"]])
        expect(kwargs[:json][:contextType]).to eq("MD")
      end
    end
  end

  describe "#statements_for" do
    it "extracts statements from the nested response shape" do
      stub_httpx_json("entriesAndGraphOfContext" => { "statements" => [{ "id" => 1, "content" => "x" }] })

      expect(described_class.new(api_key: "token").statements_for(name: "g")).to eq([{ "id" => 1, "content" => "x" }])
    end

    it "returns empty when the graph does not exist yet (the first-save path)" do
      stub_httpx_json("error" => "Please, select an existing graph context")

      expect(described_class.new(api_key: "token").statements_for(name: "brand-new-graph")).to eq([])
    end

    it "raises on any other failure so a re-save cannot create a duplicate" do
      stub_httpx_json("error" => "rate limit exceeded")

      expect { described_class.new(api_key: "token").statements_for(name: "g") }
        .to raise_error(InfranodusClient::Error, "rate limit exceeded")
    end
  end

  describe "#update_statements" do
    it "posts edits without a dry run" do
      stub_httpx_json({})

      described_class.new(api_key: "token").update_statements(name: "g", edits: [{ statementId: 1, content: "new" }])

      expect(HTTPX).to have_received(:post) do |_uri, **kwargs|
        expect(kwargs[:json]).to eq(name: "g", edits: [{ statementId: 1, content: "new" }], dryRun: false)
      end
    end
  end

  describe "error handling" do
    it "raises Error when not configured" do
      expect { described_class.new(api_key: nil).update_statements(name: "g", edits: []) }
        .to raise_error(InfranodusClient::Error)
    end

    it "reports all_failed? only when every destination errored" do
      failure = Insight::VaultNote::Result.new(status: :error, path: nil, detail: "x")
      written = Insight::VaultNote::Result.new(status: :written, path: "x", detail: "x")

      expect(Insight::SaveResult.new(a: failure)).to be_all_failed
      expect(Insight::SaveResult.new(a: failure, b: written)).not_to be_all_failed
      expect(Insight::SaveResult.new({})).not_to be_all_failed
    end

    it "raises Error when the API reports an error" do
      stub_httpx_json("error" => "bad request")

      expect { described_class.new(api_key: "token").graph_and_statements(text: "x") }
        .to raise_error(InfranodusClient::Error, "bad request")
    end
  end
end
