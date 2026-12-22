# frozen_string_literal: true

require "test_helper"

class ReceiptPdfTest < ActionDispatch::IntegrationTest
  setup do
    @john = create_user(name: "John Salva", username: "johnpdf", email: "johnpdf@example.com")
    @anna = create_user(name: "Anna Cruz", username: "annapdf", email: "annapdf@example.com")
    @group = create_group(members: [ @john, @anna ], creator: @john)
    add_expense(group: @group, actor: @john, amount: "900", description: "Dinner",
                payers: [ { user_id: @john.id, amount: "900" } ], participants: [ @john, @anna ].map { { user_id: _1.id } })
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: "johnpdf", password: "password" } }
  end

  test "the receipt downloads as a PDF" do
    get group_receipt_path(@group, @anna, format: :pdf)

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_includes response.headers["Content-Disposition"], "receipt-annapdf-"
    assert response.body.start_with?("%PDF")
  end
end
