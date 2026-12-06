# frozen_string_literal: true

class StructuredChat
  class ValidationError < StandardError; end

  MAX_RETRIES = 2

  def initialize(schema, instructions: nil, model: nil)
    @schema = schema
    @instructions = instructions
    @model = model
    @chat = build_chat
  end

  delegate :messages, to: :@chat

  def ask(message)
    (MAX_RETRIES + 1).times do |attempt|
      content = @chat.ask(message).parsed

      validate!(content)
      return content
    rescue JSON::Schema::ValidationError, JSON::ParserError => e
      raise ValidationError, e.message if attempt >= MAX_RETRIES

      Rails.logger.warn("StructuredChat validation failed (attempt #{attempt + 1}): #{e.message}")
      @chat.add_message(role: :user, content: error_feedback(e))
    end
  end

  private

  def build_chat
    chat = LLM.chat(model: @model).with_schema(@schema)
    chat = chat.with_instructions(@instructions) if @instructions
    chat
  end

  # Schematist emits a JSON Schema 2020-12 document. The json-schema gem only
  # knows drafts up to 6 and refuses the 2020-12 identifier, so it is dropped;
  # the keywords these schemas use (type, properties, required, items,
  # additionalProperties, and the length and range limits) mean the same in
  # both.
  def validate!(content)
    json_schema = @schema.new.to_json_schema.except("$schema")
    JSON::Validator.validate!(json_schema, content)
  end

  def error_feedback(error)
    <<~PROMPT
      Your response did not match the required schema:
      #{error.message}

      Please try again with a corrected response.
    PROMPT
  end
end
