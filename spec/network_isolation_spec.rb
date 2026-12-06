# frozen_string_literal: true

require "rails_helper"

# The clients here (Exa, InfraNodus) use HTTPX, which WebMock only intercepts
# through HTTPX's own adapter. Without it a spec can reach a live API.
RSpec.describe HTTPX, "network isolation" do
  it "refuses an unstubbed HTTPX request" do
    expect { HTTPX.post("https://infranodus.com/api/v1/graphAndStatements", json: {}).raise_for_status }
      .to raise_error(WebMock::NetConnectNotAllowedError)
  end

  it "serves a stubbed HTTPX request" do
    stub_request(:post, "https://infranodus.com/api/v1/graphAndStatements").to_return(status: 200, body: "{}")

    response = HTTPX.post("https://infranodus.com/api/v1/graphAndStatements", json: {})

    expect(response.status).to eq(200)
  end
end
