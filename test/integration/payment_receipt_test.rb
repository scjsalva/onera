# frozen_string_literal: true

require "test_helper"

class PaymentReceiptTest < ActionDispatch::IntegrationTest
  setup do
    @ann = create_user(name: "Ann", username: "annrc", email: "annrc@example.com")
    @ben = create_user(name: "Ben", username: "benrc", email: "benrc@example.com")
    @cal = create_user(name: "Cal", username: "calrc", email: "calrc@example.com")
    @group = create_group(members: [ @ann, @ben ], creator: @ann)
    @payment = SettlementCreator.call(group: @group, actor: @ben, params: {
      payer_id: @ben.id, recipient_id: @ann.id, amount: "250", currency_code: "PHP",
      settled_on: Date.current, payment_method: "GCash"
    }).settlement
    sign_in_as @ben
  end

  def sign_in_as(user)
    delete "/sign-out"
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: user.username, password: "password" } }
    get "/"
    patch "/email", params: { skip: "Not now" } if response.redirect?
  end

  def picture(bytes: "\xFF\xD8\xFF".b + ("x" * 2_000), type: "image/jpeg", name: "gcash.jpg")
    file = Tempfile.new([ "proof", ".jpg" ]).tap { _1.binmode; _1.write(bytes); _1.rewind }
    Rack::Test::UploadedFile.new(file.path, type, true, original_filename: name)
  end

  test "recording a payment lands on its receipt" do
    post group_settlements_path(@group), params: { settlement: {
      payer_id: @ben.id, recipient_id: @ann.id, amount: "10", currency_code: "PHP", settled_on: Date.current.to_s
    } }
    assert_redirected_to group_settlement_path(@group, Settlement.last)

    follow_redirect!
    assert_match "receipt-download", response.body
  end

  test "a proof picture is stored, shown to people who can see the payment, and to nobody else" do
    post payment_proofs_path, params: { settlement_id: @payment.id, file: picture }
    proof = PaymentProof.last
    assert_equal "image/jpeg", proof.content_type

    get payment_proof_path(proof)
    assert_response :success
    assert_equal "image/jpeg", response.media_type

    get payment_proof_path(proof, download: 1)
    assert_match "attachment", response.headers["Content-Disposition"]

    sign_in_as @cal
    get payment_proof_path(proof)
    assert_response :redirect
    post payment_proofs_path, params: { settlement_id: @payment.id, file: picture }
    assert_equal 1, PaymentProof.count
  end

  test "refuses what is not a picture, or is too big" do
    post payment_proofs_path, params: { settlement_id: @payment.id, file: picture(type: "application/pdf", name: "x.pdf") }
    post payment_proofs_path, params: { settlement_id: @payment.id, file: picture(bytes: "x" * (PaymentProof::MAX_BYTES + 1)) }

    assert_equal 0, PaymentProof.count
  end

  test "the upload component is told why a picture was refused" do
    post payment_proofs_path(format: :json), params: { settlement_id: @payment.id, file: picture(type: "application/pdf") }

    assert_response :unprocessable_entity
    assert_match "JPEG, PNG or WebP", response.parsed_body["error"]
  end

  test "only whoever added a picture can remove it" do
    post payment_proofs_path, params: { settlement_id: @payment.id, file: picture }
    proof = PaymentProof.last

    sign_in_as @ann
    delete payment_proof_path(proof)
    assert PaymentProof.exists?(proof.id)

    sign_in_as @ben
    delete payment_proof_path(proof)
    refute PaymentProof.exists?(proof.id)
  end
end
