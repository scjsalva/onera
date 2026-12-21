# frozen_string_literal: true

require "test_helper"

class SettleUpBreakdownTest < ActionDispatch::IntegrationTest
  setup do
    @john = create_user(name: "John Salva", username: "johnsb", email: "johnsb@example.com")
    @charlene = create_user(name: "Charlene Tan", username: "charsb", email: "charsb@example.com")
    @carl = create_user(name: "Carl Cruz", username: "carlsb", email: "carlsb@example.com")
    @group = create_group(members: [ @john, @charlene, @carl ], creator: @john)
    owe = ->(payer, debtor, amount, currency = "PHP") {
      add_expense(group: @group, actor: payer, amount:, currency_code: currency,
                  payers: [ { user_id: payer.id, amount: } ], participants: [ { user_id: debtor.id } ])
    }
    owe.(@john, @charlene, "10929.41")
    owe.(@john, @carl, "1620")
    owe.(@charlene, @john, "356.39", "SGD")
    owe.(@charlene, @carl, "178.19", "SGD")

    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: "johnsb", password: "password" } }
  end

  test "each payment opens onto what the payer's balance is made of, adding up exactly" do
    get group_settle_up_path(@group, format: :json), params: { currency: "PHP", rates: { "SGD" => "49.278" } }
    body = response.parsed_body

    transfers = body["transfers"].to_h { [ it.dig("from", "name"), it["formatted"] ] }
    assert_equal({ "Carl Cruz" => "₱10,400.85", "John Salva" => "₱5,012.78" }, transfers)

    carl = body.dig("breakdown", @carl.id.to_s)
    assert_equal "-₱10,400.85", carl["total"]
    assert_equal [ [ "Owes John", "₱1,620.00" ], [ "Owes Charlene", "S$178.19" ] ],
                 carl["lines"].flat_map { |line| line["pairs"].map { [ "Owes #{it['name']}", it["formatted"] ] } }
    assert_equal [ -162_000, -878_085 ], carl["lines"].map { it["minor"] }
    assert_nil carl["rounding"]
  end

  test "a single-currency group does not claim anything was locked" do
    get group_settle_up_path(@group)
    assert_response :success
  end
end
