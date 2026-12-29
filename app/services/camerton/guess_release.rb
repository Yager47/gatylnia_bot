require "erb"
require "telegram/bot"

module Camerton
  # "вгадай реліз": a game for one member. The bot shows another member's
  # review of a song or an album in this chat, with the names hidden
  # (ReviewMasker), and six releases of the same kind from the chat as
  # buttons. Only the player's press counts (CallbackQueryHandler); it edits
  # the message to the answer, who wrote the review and the player's tally,
  # and swaps the release buttons for a 🎯 Ще раз button that starts the next
  # round as a new message.
  #
  # A round's review is picked at random from all that qualify, songs and
  # albums together. A review qualifies when it's of a resolved release of a
  # kind the chat has enough options for, written by someone else, not shown
  # to this player before, and its replies have at least MIN_WORDS words,
  # before masking and after. It needn't be about the sound: a joke about
  # the cover will do (Review#guessable).
  #
  # Reviews and releases come from the chat and its hidden archives
  # (Chat#guess_archives), which only this game reads.
  class GuessRelease
    MIN_WORDS = 2
    # Reviews to try when masking leaves one too short.
    CANDIDATES = 3
    # Button labels are cut to this many characters (two buttons per row).
    LABEL_LENGTH = 40
    CALLBACK_DATA = /\Agg:(\d+):(\d|n)\z/
    NEXT = "n".freeze

    # Release kind => [header, question].
    KIND_TEXTS = {
      "song" => [ "Вгадай пісню", "Яка це пісня?" ],
      "album" => [ "Вгадай альбом", "Який це альбом?" ]
    }.freeze

    NO_REVIEWS = "Нема відгуків, які ти ще не вгадував. Пиши відгуки — буде з чого грати.".freeze
    NOT_ENOUGH_RELEASES = "Для гри треба хоча б #{GuessGame::OPTIONS} пісень або #{GuessGame::OPTIONS} альбомів у чаті.".freeze
    UNAVAILABLE = "ШІ зараз не відповідає, спробуй трохи пізніше.".freeze

    # What a press does: edit the pressed message to `edit` and/or send
    # `post` as a new message (Response::Html or String), each if present.
    Press = Data.define(:edit, :post)

    # A new round for user as a Response::Html, or a String when there's
    # nothing to play.
    def self.start(chat:, user:, masker: ReviewMasker.new, random: Random)
      new(chat: chat, user: user, masker: masker, random: random).start
    end

    # data: a pressed button's callback data; user: who pressed it (nil when
    # the bot doesn't know them). A Press, or nil when the data isn't ours or
    # the game isn't theirs.
    def self.press(chat:, user:, data:, masker: ReviewMasker.new, random: Random)
      match = CALLBACK_DATA.match(data.to_s)
      return unless match && user

      game = chat.guess_games.find_by(id: match[1], user: user)
      return unless game

      round = new(chat: chat, user: user, masker: masker, random: random)
      match[2] == NEXT ? round.next_after(game) : round.answer(game, match[2].to_i)
    end

    def self.ours?(data)
      CALLBACK_DATA.match?(data.to_s)
    end

    def initialize(chat:, user:, masker:, random:)
      @chat = chat
      @user = user
      @masker = masker
      @random = random
    end

    def start
      create_game { |game| game.save! }
    end

    # A press on one of the six releases. The first press is the answer; any
    # later one (or a retried update) shows the same result again.
    def answer(game, index)
      chosen_id = game.option_release_ids[index]
      return unless chosen_id

      GuessGame.where(id: game.id, answered_at: nil)
               .update_all(chosen_release_id: chosen_id, correct: chosen_id == game.release_id, answered_at: Time.current, updated_at: Time.current)
      Press.new(edit: result(game.reload), post: nil)
    end

    # 🎯 Ще раз: a new round, only from the player's latest one once it's
    # answered, so a double press doesn't start two. Checked again under the
    # game row lock: of two presses at once, the second waits for the first
    # round to be saved, sees it and drops its own.
    def next_after(game)
      return unless game.answered? && !newer_game?(game)

      outcome = create_game do |new_game|
        GuessGame.transaction do
          game.lock!
          next false if newer_game?(game)

          new_game.save!
        end
      end
      outcome && Press.new(edit: nil, post: outcome)
    end

    private

    # Picks a review, masks it and builds the round; save decides whether it
    # is saved (returns false to drop it). The round's message, a String
    # when there's nothing to play, or nil when save dropped it.
    def create_game(&save)
      kinds = playable_kinds
      return NOT_ENOUGH_RELEASES if kinds.empty?

      candidates = candidate_reviews(kinds).to_a
      return NO_REVIEWS if candidates.empty?

      candidates.each do |review|
        text = @masker.call(release: review.release, messages: review.messages.sort_by(&:sent_at))
        return UNAVAILABLE unless text
        next if words(text) < MIN_WORDS

        game = @chat.guess_games.build(user: @user, review: review, release: review.release, review_text: text,
          option_release_ids: options(review.release))
        return question(game) if save.call(game) != false
        return
      end

      NO_REVIEWS
    end

    # The chat and its hidden archives.
    def source_chat_ids
      @source_chat_ids ||= [ @chat.id, *@chat.guess_archives.ids ]
    end

    # Releases shared or reviewed in the source chats, that can be options.
    def chat_releases
      releases = Release.resolved.where(merged_into_id: nil).where.not(artist: nil)
      releases.where(id: ReleaseShare.where(chat_id: source_chat_ids).select(:release_id))
        .or(releases.where(id: Review.where(chat_id: source_chat_ids).select(:release_id)))
    end

    # The kinds ("song", "album") with enough releases for a round's options.
    def playable_kinds
      chat_releases.group(:kind).count.select { |_kind, count| count >= GuessGame::OPTIONS }.keys
    end

    # A few random qualifying reviews of releases of these kinds, with their
    # release and replies (three queries). ORDER BY RANDOM() reads every
    # qualifying review; fine for a chat's few hundred.
    def candidate_reviews(kinds)
      long_enough = ReviewMessage.joins(:review).where(reviews: { chat_id: source_chat_ids })
                                 .group(:review_id)
                                 .having("SUM(cardinality(regexp_split_to_array(trim(review_messages.text), '\\s+'))) >= ?", MIN_WORDS)
                                 .select(:review_id)
      shown = @chat.guess_games.where(user: @user).where.not(review_id: nil).select(:review_id)

      Review.where(chat_id: source_chat_ids).joins(:release)
           .merge(Release.resolved.where(kind: kinds).where.not(artist: nil))
           .where.not(user_id: @user.id)
           .where.not(id: shown)
           .where(id: long_enough)
           .where("reviews.score IS NOT NULL OR reviews.summary IS NOT NULL OR reviews.guessable")
           .order(Arel.sql("RANDOM()"))
           .limit(CANDIDATES)
           .includes(:release, :messages)
    end

    # The answer and five others of its kind, shuffled.
    def options(answer)
      others = chat_releases.where(kind: answer.kind).where.not(id: answer.id).order(Arel.sql("RANDOM()")).limit(GuessGame::OPTIONS - 1).pluck(:id)
      [ answer.id, *others ].shuffle(random: @random)
    end

    def newer_game?(game)
      @chat.guess_games.where(user: @user).where("id > ?", game.id).exists?
    end

    # Words with at least one letter: the mask and a bare "8/10" don't count.
    def words(text)
      text.split.count { |word| word.match?(/\p{L}/) && !word.include?(ReviewMasker::MASK) }
    end

    def question(game)
      text = [ header(game), quote(game), KIND_TEXTS.fetch(game.release.kind).last ].join("\n\n")
      buttons = game.options.each_with_index.map { |release, index| button(label(release), game, index) }
      Response::Html.new(text: text, markup: keyboard(buttons.each_slice(2).to_a))
    end

    def result(game)
      right = "<b>#{escape(name(game.release))}</b>"
      lines = [ game.correct? ? "✅ Вгадав! Це #{right}." : "❌ Мимо: ти обрав #{escape(name(game.chosen_release))}. Це #{right}." ]
      lines << "Відгук: #{escape(reviewer(game))}" if game.review
      lines << tally(game)

      text = [ header(game), quote(game), lines.join("\n") ].join("\n\n")
      Response::Html.new(text: text, markup: keyboard([ [ button("🎯 Ще раз", game, NEXT) ] ]))
    end

    def header(game)
      "🎯 <b>#{KIND_TEXTS.fetch(game.release.kind).first}</b> · грає #{escape(@chat.member_names.first_name(game.user))}"
    end

    def quote(game)
      "<blockquote>#{escape(game.review_text)}</blockquote>"
    end

    # "Петро, 9/10", or just the name when the review has no score.
    def reviewer(game)
      name = @chat.member_names.name(game.review.user)
      game.review.score ? "#{name}, #{game.review.score}/10" : name
    end

    # Two queries; counts every answered round in this chat.
    def tally(game)
      rounds = @chat.guess_games.answered.where(user: game.user)
      "Рахунок: #{rounds.where(correct: true).count} з #{rounds.count}"
    end

    def name(release)
      [ release.artist, release.title ].compact.join(" — ")
    end

    def label(release)
      name(release).truncate(LABEL_LENGTH, omission: "…")
    end

    def button(label, game, choice)
      Telegram::Bot::Types::InlineKeyboardButton.new(text: label, callback_data: "gg:#{game.id}:#{choice}")
    end

    def keyboard(rows)
      Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: rows)
    end

    def escape(text)
      ERB::Util.html_escape(text)
    end
  end
end
