module Camerton
  # The year recap's AI lines on each member's card: a title for their year
  # (on the image card), a joke horoscope for the next year and a roast, written from the member's numbers
  # (YearRecapBuilder) and what they said about the music this year. One
  # model call per member; a member the model fails for gets neither line,
  # and the recap goes out without them.
  class YearRecapAi
    MODEL = OpenAiClient::CHAT_MODEL
    # Of the member's year, the best- and worst-scored reviews with a
    # summary, this many each, as material for the jokes.
    QUOTES = 10

    TASK = <<~TEXT.freeze
      Це підсумки року в музичному чаті Камертон: друзі скидають пісні й альбоми та оцінюють їх від 1 до 10.
      Тобі дають цифри одного учасника за рік і що він казав про музику (короткі перекази його відгуків, з оцінкою).
      Напиши українською, на "ти", у своєму звичному стилі, спираючись на конкретні релізи, артистів, стилі й цифри:
      - horoscope: жартівливий музичний гороскоп на наступний рік, 2–3 речення, до 50 слів.
      - roast: жорстка, але дружня й смішна образа за його музичний рік, 1–2 речення, до 40 слів.
      - title: прізвисько за його музичний рік, 2–4 слова, без лапок і емодзі (наприклад: Джазовий інквізитор).
      Не починай зі звертання чи імені: імʼя вже стоїть на картці. Не вигадуй релізів, яких нема в даних.
    TEXT

    SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[title horoscope roast],
      properties: { title: { type: "string" }, horoscope: { type: "string" }, roast: { type: "string" } }
    }.freeze

    def initialize(chat:, client: OpenAiClient.build)
      @chat = chat
      @client = client
    end

    # Adds "title", "horoscope" and "roast" to each member of YearRecapBuilder's data
    # (nil when the model failed) and returns the data.
    def add(data)
      data.fetch("members").each do |member|
        lines = write(member, data.fetch("year"))
        %w[title horoscope roast].each { |key| member[key] = lines&.fetch(key) }
      end
      data
    end

    private

    def write(member, year)
      response = @client.chat.completions.create(
        model: MODEL,
        reasoning_effort: :low,
        messages: [
          { role: "system", content: AnswerFiles.text("lib/ai_prompt/v2.txt") },
          { role: "system", content: TASK },
          { role: "user", content: JSON.generate(input(member, year)) }
        ],
        response_format: { type: "json_schema", json_schema: { name: "year_recap_lines", strict: true, schema: SCHEMA } }
      )
      lines = JSON.parse(response.choices[0].message.content).transform_values(&:strip)
      lines if lines.values.all?(&:present?)
    rescue OpenAI::Errors::Error, JSON::ParserError => e
      Rails.logger.warn("[Camerton::YearRecapAi] Member #{member['user_id']}: #{e.class}: #{e.message}")
      nil
    end

    def input(member, year)
      user = User.find(member["user_id"])
      {
        year: year,
        next_year: year + 1,
        name: @chat.member_names.name(user),
        scores: member["scores"],
        average: member["average"],
        favourite: review(member["favourite"]),
        least_liked: review(member["hated"]),
        top_artist: member["top_artist"],
        top_styles: member["top_styles"].pluck("name"),
        longest_streak_days: member.dig("longest_streak", "days"),
        achievements: member.dig("achievements", "count"),
        biggest_change_of_mind: member["change_of_mind"]&.then { |change| { release: release_name(change["release_id"]), from: change["from"], to: change["to"] } },
        best_received_share: member["best_share"]&.then { |share| { release: release_name(share["release_id"]), average_from_others: share["average"] } },
        reviews: quotes(user, year)
      }
    end

    def review(card)
      { release: release_name(card["release_id"]), score: card["score"], said: card["summary"] } if card
    end

    def release_name(release_id)
      name_of(Release.find(release_id))
    end

    def name_of(release)
      [ release.artist, release.title ].compact.join(" — ").presence || release.url
    end

    # [{ release, score, said }, ...]: the member's best and worst reviews of
    # the year that have a summary.
    def quotes(user, year)
      reviews = Achievements::Reviews.first_sent_in(@chat, Time.zone.local(year).all_year)
        .where(user: user).where.not(summary: [ nil, "" ]).includes(:release)
      [ reviews.order(score: :desc, id: :asc).limit(QUOTES), reviews.order(score: :asc, id: :asc).limit(QUOTES) ]
        .flat_map(&:to_a).uniq.map do |quoted|
          { release: name_of(quoted.release), score: quoted.score, said: quoted.summary }
        end
    end
  end
end
