module Gatylnia
  # The гатильня recap's AI lines for each member (see YearRecapJokes), from
  # their numbers and the titles they won. Each call sees what the earlier
  # members got: written apart, the jokes came out nearly the same.
  class YearRecapAi
    TASK = <<~TEXT.freeze
      Це підсумки року в чаті друзів «Гатильня»: вони відмічають кожне гатіння (похід в туалет), каву й підходи віджимань
      та дарують одне одному жмихкоїни за вдалі повідомлення.
      Тобі дають цифри одного учасника за рік. Кава й віджимання рахуються лише з жовтня, жмихкоїни з травня.
      Напиши українською, на "ти", у своєму звичному стилі, спираючись на конкретні цифри:
      - horoscope: жартівливий туалетний гороскоп на наступний рік, 2–3 речення, до 50 слів.
      - roast: жорстка, але дружня й смішна образа за його рік, 1–2 речення, до 40 слів.
      - title: прізвисько за його рік, 2–4 слова, без лапок і емодзі. Не «Гатун року»: це назва нагороди, вона вже є на картці.
      Не починай зі звертання чи імені: імʼя вже стоїть на картці. Не вигадуй цифр, яких нема в даних.
      Якщо gatun_of_the_year true, це переможець року за кількістю гатінь: обіграй це.
      already_written: що ти вже написав іншим учасникам. Не повторюй звідти слів прізвиськ, порівнянь і початків речень.
    TEXT

    def initialize(chat:, client: OpenAiClient.build)
      @chat = chat
      @jokes = YearRecapJokes.new(client: client)
    end

    # Adds "title", "horoscope" and "roast" to each member of
    # YearRecapBuilder's data and returns it; all nil for a member the model
    # failed for.
    def add(data)
      users = User.where(id: data.fetch("members").pluck("user_id")).index_by(&:id)
      written = []
      data.fetch("members").each do |member|
        @jokes.add(member, task: TASK, input: { **input(member, users.fetch(member["user_id"]), data), already_written: written })
        written << member.slice("title", "roast", "horoscope") if member["roast"]
      end
      data
    end

    private

    def input(member, user, data)
      titles = data.fetch("titles").select { |title| title["user_ids"].include?(user.id) }
      {
        year: data.fetch("year"),
        next_year: data.fetch("year") + 1,
        name: @chat.member_names.name(user),
        gatun_of_the_year: data.fetch("winner_ids").include?(user.id),
        gatos: member["gatos"],
        most_gatos_in_a_day: member.dig("gato_record", "total"),
        longest_streak_days: member["gato_streak"],
        coffees: member["coffee"],
        push_up_sets: member["push_ups"],
        zhmykhcoins: member["points"],
        titles: titles.to_h { |title| [ YearRecapMessages::TITLES.fetch(title["code"])[1], title["value"] ] }
      }
    end
  end
end
