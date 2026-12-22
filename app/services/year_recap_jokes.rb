# Has the AI write a year recap member's lines from their numbers: a title
# for their year (on the image card), a joke horoscope for the next year and
# a roast, in the bot's voice. One model call per member.
class YearRecapJokes
  MODEL = OpenAiClient::CHAT_MODEL

  SCHEMA = {
    type: "object",
    additionalProperties: false,
    required: %w[title horoscope roast],
    properties: { title: { type: "string" }, horoscope: { type: "string" }, roast: { type: "string" } }
  }.freeze

  def initialize(client: OpenAiClient.build)
    @client = client
  end

  # Adds "title", "horoscope" and "roast" to member; all nil when the model
  # fails or leaves one empty, and the recap goes out without them.
  # task: the recap's own instructions; input: what the model gets.
  def add(member, task:, input:)
    lines = write(task, input, member["user_id"])
    %w[title horoscope roast].each { |key| member[key] = lines&.fetch(key) }
  end

  private

  def write(task, input, user_id)
    response = @client.chat.completions.create(
      model: MODEL,
      reasoning_effort: :low,
      messages: [
        { role: "system", content: AnswerFiles.text("lib/ai_prompt/v2.txt") },
        { role: "system", content: task },
        { role: "user", content: JSON.generate(input) }
      ],
      response_format: { type: "json_schema", json_schema: { name: "year_recap_lines", strict: true, schema: SCHEMA } }
    )
    lines = JSON.parse(response.choices[0].message.content).transform_values(&:strip)
    lines if lines.values.all?(&:present?)
  rescue OpenAI::Errors::Error, JSON::ParserError => e
    Rails.logger.warn("[YearRecapJokes] Member #{user_id}: #{e.class}: #{e.message}")
    nil
  end
end
