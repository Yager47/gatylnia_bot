module Camerton
  # For "вгадай альбом": a member's review of an album with everything that
  # names it hidden as MASK (artist, album, its tracks, band members), in any
  # spelling, Cyrillic included. Everything else stays word for word.
  class ReviewMasker
    MASK = "▒▒▒".freeze
    MODEL = OpenAiClient::CHAT_MODEL

    PROMPT = <<~TEXT.freeze
      You get an album (artist and title) and what one member of a Ukrainian friends' music chat wrote about it,
      one reply per line. Their friends will read it and guess which album it is, so hide whatever gives the answer away.
      - Replace with #{MASK} every mention of: the artist or band, the album title, any song on this album,
        band members, and the artist's other albums and songs. In any language, spelling or transliteration
        ("Radiohead", "радіохед", "редіохед", "Том Йорк"), nicknames and abbreviations, and inside longer words.
      - Change nothing else: keep every other word, typo, slang, swearing, emoji, score and line break exactly as written.
        Don't translate, fix, shorten or add anything.
      Return the text with the names hidden.
    TEXT

    SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[text],
      properties: { text: { type: "string" } }
    }.freeze

    def initialize(client: OpenAiClient.build)
      @client = client
    end

    # release: the album; messages: its review's ReviewMessages, oldest first.
    # The masked text, or nil when OpenAI fails or returns nothing.
    def call(release:, messages:)
      response = @client.chat.completions.create(
        model: MODEL,
        reasoning_effort: :low,
        messages: [ { role: "system", content: PROMPT }, { role: "user", content: input(release, messages) } ],
        response_format: { type: "json_schema", json_schema: { name: "masked_review", strict: true, schema: SCHEMA } }
      )
      JSON.parse(response.choices[0].message.content)["text"].to_s.strip.presence
    rescue OpenAI::Errors::Error, JSON::ParserError => e
      Rails.logger.warn("[Camerton::ReviewMasker] Masking failed: #{e.class}: #{e.message}")
      nil
    end

    private

    def input(release, messages)
      JSON.generate(
        album: { artist: release.artist, title: release.title },
        review: messages.map { |message| message.text.strip }.join("\n")
      )
    end
  end
end
