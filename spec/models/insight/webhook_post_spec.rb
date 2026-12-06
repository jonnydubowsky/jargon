# frozen_string_literal: true

require "rails_helper"

RSpec.describe Insight::WebhookPost do
  let(:insight) { create(:insight, title: "Key Insight") }
  let(:url) { "https://hooks.example.com/insights?token=secret" }

  # Answers the webhook with 200 and keeps the JSON it was sent.
  def capture_post
    posted = []
    stub_request(:post, url).to_return do |request|
      posted << JSON.parse(request.body)
      { status: 200 }
    end
    posted
  end

  it "posts the note and its front matter as JSON" do
    posted = capture_post

    result = described_class.new(insight, url:, vault_path: nil).save

    expect(result).to be_posted
    expect(posted.size).to eq(1)
    expect(posted.first).to include("id" => insight.nanoid, "slug" => insight.slug, "title" => "Key Insight")
    expect(posted.first["front_matter"]).to include("type" => "insight", "id" => insight.nanoid)
    expect(posted.first["markdown"]).to include("The main takeaway from the article.")
  end

  it "sends the saved note, so keys other systems added travel with it" do
    posted = capture_post

    Dir.mktmpdir do |dir|
      Insight::VaultNote.new(insight, vault_path: dir).save
      path = File.join(dir, "Insights", "#{insight.slug}.md")
      File.write(path, File.read(path).sub("status: active", "status: reference"))

      described_class.new(insight, url:, vault_path: dir).save

      expect(posted.first["front_matter"]["status"]).to eq("reference")
      expect(posted.first["markdown"]).to include("status: reference")
    end
  end

  it "names only the host in its report, never the full URL" do
    stub_request(:post, url).to_return(status: 200)

    result = described_class.new(insight, url:, vault_path: nil).save

    expect(result.detail).to include("hooks.example.com")
    expect(result.detail).not_to include("secret")
  end

  it "reports an error when the receiver rejects the post" do
    stub_request(:post, url).to_return(status: 500)

    result = described_class.new(insight, url:, vault_path: nil).save

    expect(result).to be_error
    expect(result.detail).not_to include("secret")
  end

  it "reports an error when the receiver cannot be reached" do
    stub_request(:post, url).to_timeout

    expect(described_class.new(insight, url:, vault_path: nil).save).to be_error
  end

  it "skips when no webhook URL is configured" do
    result = described_class.new(insight, url: nil, vault_path: nil).save

    expect(result).to be_skipped
    expect(described_class).not_to be_configured
  end
end
