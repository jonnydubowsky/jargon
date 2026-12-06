# frozen_string_literal: true

class Insight
  # Posts the saved note to a webhook: the markdown and its front matter as
  # one JSON object (docs/INSIGHT_SAVE_SPEC.md). The URL may carry a token, so
  # reports and logs name the receiving host only.
  class WebhookPost
    Result = Data.define(:status, :detail) do
      def posted? = status == :posted
      def skipped? = status == :skipped
      def error? = status == :error
    end

    TIMEOUT = 10

    class << self
      def key = :webhook
      def label = "Webhook"
      def configured? = url.present?
      def url = ENV["JARGON_SAVE_WEBHOOK_URL"].presence
      def error_result(detail) = Result.new(status: :error, detail:)
    end

    def initialize(insight, url: self.class.url, vault_path: VaultNote.vault_path)
      @insight = insight
      @url = url
      @note = VaultNote.new(insight, vault_path:)
    end

    def save
      return Result.new(status: :skipped, detail: "Webhook skipped (JARGON_SAVE_WEBHOOK_URL not set).") if @url.blank?

      HTTPX.post(@url, json: payload, timeout: { request_timeout: TIMEOUT }).raise_for_status

      Result.new(status: :posted, detail: "Posted to webhook at #{host}.")
    rescue HTTPX::Error, SystemCallError, URI::InvalidURIError, Psych::Exception => e
      Rails.logger.error("Insight::WebhookPost failed for #{@insight.nanoid} at #{host}: #{e.class}")
      self.class.error_result("Webhook post to #{host} failed.")
    end

    private

    def payload
      {
        id: @insight.nanoid,
        slug: @insight.to_param,
        title: @insight.title,
        front_matter: @note.front_matter,
        markdown: @note.markdown
      }
    end

    def host
      URI.parse(@url).host || "the configured URL"
    rescue URI::InvalidURIError
      "the configured URL"
    end
  end
end
