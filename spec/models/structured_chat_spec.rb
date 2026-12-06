# frozen_string_literal: true

require "rails_helper"

RSpec.describe StructuredChat do
  let(:valid_response) do
    { "insights" => [{ "title" => "Test", "body" => "Body", "snippet" => "Snippet" }] }
  end

  let(:invalid_response) do
    { "insights" => "not an array" }
  end

  describe "#ask" do
    it "returns the parsed content when the response is valid" do
      stub_llm_chat(default: valid_response)

      result = described_class.new(InsightsSchema).ask("test")

      expect(result).to eq(valid_response)
    end

    it "retries with the validation error as feedback and succeeds" do
      stub_llm_chat_sequence(invalid_response, valid_response)
      structured_chat = described_class.new(InsightsSchema)

      result = structured_chat.ask("test")

      expect(result).to eq(valid_response)
      feedback = structured_chat.messages.select { |m| m.role == :user }.map(&:content)
      expect(feedback).to include(a_string_including("did not match the required schema"))
    end

    it "raises ValidationError after max retries" do
      stub_llm_chat(default: invalid_response)

      expect { described_class.new(InsightsSchema).ask("test") }
        .to raise_error(StructuredChat::ValidationError)
    end

    it "raises ValidationError when the reply is not JSON" do
      stub_llm_chat(default: "I could not produce JSON for that.")

      expect { described_class.new(InsightsSchema).ask("test") }
        .to raise_error(StructuredChat::ValidationError)
    end

    it "sends the instructions as the system message when provided" do
      stub_llm_chat(default: valid_response)
      structured_chat = described_class.new(InsightsSchema, instructions: "Be helpful")

      structured_chat.ask("test")

      system_messages = structured_chat.messages.select { |m| m.role == :system }.map(&:content)
      expect(system_messages).to eq(["Be helpful"])
    end
  end
end
