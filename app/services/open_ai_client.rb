class OpenAiClient
  # One chat model for every feature: OpenAI retires models (gpt-5-mini shut
  # down 2026-12-11), so a replacement is a one-line change.
  CHAT_MODEL = "gpt-5.4-mini".freeze

  # A missing OPENAI_API_KEY raises here instead of failing later with a 401.
  def self.build
    OpenAI::Client.new(api_key: ENV.fetch("OPENAI_API_KEY"))
  end
end
