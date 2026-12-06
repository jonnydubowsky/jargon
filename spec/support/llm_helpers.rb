# frozen_string_literal: true

require "ruby_llm/test_helper"

# Scripts what the model replies. Chats are real RubyLLM::Chat objects answered
# by RubyLLM::TestHelper, so specs exercise the same response handling as
# production (structured output arrives as JSON text and is read through
# Message#parsed). Embeddings are not covered by the test helper and are
# stubbed at the LLM boundary.
module LLMHelpers
  # Default reply that covers all common schemas
  DEFAULT_LLM_RESPONSE = {
    "queries" => [],
    "insights" => [],
    "name" => "Default Name",
    "summary" => "Default summary",
    "title" => "Default Title",
    "body" => "Default body",
    "snippet" => "Default snippet"
  }.freeze

  # Every chat answers with the same reply.
  def stub_llm_chat(responses = {})
    stub_replies(llm_reply(responses.key?(:default) ? responses[:default] : DEFAULT_LLM_RESPONSE))
  end

  # Chats answer with each reply in order; the last one repeats.
  def stub_llm_chat_sequence(*responses)
    stub_replies(*responses.map { |response| llm_reply(response) })
  end

  # Every chat request fails with the given error.
  def stub_llm_chat_error(error)
    stub_replies(error)
  end

  def stub_llm_embed(vectors = nil)
    vectors ||= Array.new(1536, 0.1)
    allow(LLM).to receive(:embed).and_return(
      instance_double(RubyLLM::Embedding, vectors:)
    )
  end

  def stub_llm
    stub_llm_chat
    stub_llm_embed
  end

  private

  def llm_reply(response)
    response.is_a?(String) ? response : response.to_json
  end
end

RSpec.configure do |config|
  config.include RubyLLM::TestHelper
  config.include LLMHelpers
end
