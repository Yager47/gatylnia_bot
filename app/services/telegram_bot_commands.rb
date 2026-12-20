# The slash commands Telegram lists in the ☰ Menu button of every group the
# bot is in. Only /menu (Camerton::Menu): command names must be Latin, and
# the rest of the commands are Ukrainian text after "@bot".
class TelegramBotCommands
  COMMANDS = [ { command: "menu", description: "Меню Камертону" } ].freeze

  def initialize(client: TelegramClient.build)
    @client = client
  end

  def register
    @client.api.set_my_commands(commands: COMMANDS, scope: { type: "all_group_chats" })
  end
end
