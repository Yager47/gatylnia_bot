require "telegram/bot"

module Camerton
  # The Ще button under "що послухати" (ToListen) and "що переслухати"
  # (Relisten). A list longer than a page is saved as a PagedList and its
  # reply gets « Назад / Ще » buttons whose callback data name the list and
  # the page to show ("pl:<id>:<page>"). A press re-renders that page from
  # the current data and edits the message in place (CallbackQueryHandler),
  # so pressing twice shows the same page. Only the member who sent the
  # command turns the pages; anyone else's press does nothing.
  class ListPages
    CALLBACK_DATA = /\Apl:(\d+):(\d+)\z/
    # Fits PagedList's integer column.
    SEEDS = 0...2**31

    # The first page of a new list (an unsaved PagedList), as a Response::Html.
    def self.start(paged_list)
      new(paged_list).render(0)
    end

    # data: a pressed button's callback data; user: who pressed it (nil when
    # the bot doesn't know them). The page as a Response::Html, or nil when
    # the data isn't ours, names no list in this chat, or the list isn't
    # theirs.
    def self.turn(chat:, user:, data:)
      match = CALLBACK_DATA.match(data.to_s)
      return unless match && user

      paged_list = chat.paged_lists.find_by(id: match[1], requested_by: user)
      paged_list && new(paged_list).render(match[2].to_i)
    end

    def self.new_seed
      rand(SEEDS)
    end

    def initialize(paged_list)
      @paged_list = paged_list
    end

    # Only a list of more than one page is saved and gets buttons; one that
    # shrank to a page loses them.
    def render(page)
      list = build(page)
      text = list.text
      return Response::Html.new(text: text) if list.pages == 1

      @paged_list.save! if @paged_list.new_record?
      Response::Html.new(text: text, markup: keyboard(list.page, list.pages))
    end

    private

    def build(page)
      options = { chat: @paged_list.chat, user: @paged_list.user, kind: @paged_list.kind, query: @paged_list.query, page: page }
      if @paged_list.relisten?
        Relisten.new(**options, random: Random.new(@paged_list.seed))
      else
        ToListen.new(**options, show_skips: @paged_list.show_skips)
      end
    end

    def keyboard(page, pages)
      buttons = []
      buttons << button("« Назад", page - 1) if page.positive?
      buttons << button("Ще »", page + 1) if page < pages - 1
      Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: [ buttons ])
    end

    def button(label, page)
      Telegram::Bot::Types::InlineKeyboardButton.new(text: label, callback_data: "pl:#{@paged_list.id}:#{page}")
    end
  end
end
