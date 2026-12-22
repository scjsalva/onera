# frozen_string_literal: true

# The receipt as a PDF, to send to whoever is being asked to pay. Laid out like
# the page: who owes whom and how much, what it's for, what comes off, total.
class ReceiptPdf
  FONTS = Rails.root.join("vendor/fonts")
  INK = "1F2430"
  MUTED = "6B7280"
  SAND = "A16207"

  def initialize(receipt, viewer:, group: nil)
    @receipt = receipt
    @viewer = viewer
    @group = group
  end

  def filename = "receipt-#{receipt.other.username}-#{Date.current.iso8601}.pdf"

  def render
    pdf = Prawn::Document.new(page_size: "A5", margin: 36, info: { Title: title, Creator: "Onera" })
    pdf.font_families.update("Noto" => { normal: FONTS.join("NotoSans-Regular.ttf").to_s,
                                         bold: FONTS.join("NotoSans-Bold.ttf").to_s })
    pdf.font "Noto"
    pdf.fill_color INK

    header(pdf)
    if receipt.empty?
      pdf.text "Nothing between you.", align: :center, color: MUTED
    else
      sections.each { |name, hint, lines| section(pdf, name, hint, lines) }
      total(pdf)
    end
    footnotes(pdf)
    pdf.render
  end

  private

  attr_reader :receipt, :viewer, :group

  def owes_you? = receipt.total_minor >= 0
  def first = receipt.other.name.split.first
  def money(minor) = MoneyAmount.new(minor, receipt.currency).format
  def title = owes_you? ? "#{first} owes #{viewer.name.split.first}" : "#{viewer.name.split.first} owes #{first}"

  def sections
    charges, deductions = owes_you? ? [ receipt.charges, receipt.deductions ] : [ receipt.deductions, receipt.charges ]
    [ [ "Charges", owes_you? ? "What #{first} owes #{viewer.name.split.first} for" : "What #{viewer.name.split.first} owes #{first} for", charges ],
      [ "Deductions", "Already paid, or owed the other way", deductions ] ].reject { _3.empty? }
  end

  def header(pdf)
    pdf.text title, align: :center, size: 11, color: MUTED
    pdf.text money(receipt.total_minor.abs), align: :center, size: 26, style: :bold
    context = group ? group.name : "Every group shared, and just the two of them"
    pdf.text "#{context} · #{Date.current.strftime('%-d %b %Y')}", align: :center, size: 9, color: MUTED
    pdf.move_down 14
  end

  def section(pdf, name, hint, lines)
    rule(pdf, dashed: true)
    pdf.text name.upcase, size: 8, style: :bold, color: MUTED, character_spacing: 0.6
    pdf.text hint, size: 8, color: MUTED
    pdf.move_down 6
    lines.each do |line|
      place = line.place unless group
      amount = money(line.minor) + (line.estimated? ? " est." : "")
      row(pdf, line.date.strftime("%-d %b"), line.description, place, amount)
    end
    row(pdf, "", "Subtotal", nil, money(lines.sum(&:minor)), muted: true)
    pdf.move_down 8
  end

  def row(pdf, date, label, sub, amount, muted: false)
    pdf.start_new_page if pdf.cursor < 40
    top = pdf.cursor
    width = pdf.bounds.width
    color = muted ? MUTED : INK
    bottoms = []
    pdf.bounding_box([ 0, top ], width: 44) { pdf.text date, size: 8, color: MUTED }
    bottoms << pdf.cursor
    pdf.bounding_box([ 48, top ], width: width - 48 - 96) do
      pdf.text label, size: 10, color: color
      pdf.text sub, size: 8, color: MUTED if sub
    end
    bottoms << pdf.cursor
    pdf.bounding_box([ width - 92, top ], width: 92) { pdf.text amount, size: 10, align: :right, color: color }
    bottoms << pdf.cursor
    pdf.move_cursor_to bottoms.min - 4
  end

  def total(pdf)
    pdf.stroke_color INK
    pdf.line_width 1.5
    pdf.stroke_horizontal_rule
    pdf.move_down 8
    top = pdf.cursor
    pdf.text "Total", size: 12, style: :bold
    pdf.move_cursor_to top
    pdf.text money(receipt.total_minor.abs), size: 12, style: :bold, align: :right
    pdf.move_down 10
  end

  def footnotes(pdf)
    if receipt.estimated?
      pdf.text "Amounts marked est. are at today's rate. They're fixed once the expense is converted.", size: 8, color: SAND
    end
    return if receipt.missing.empty?

    pdf.text "Leaves out what's in #{receipt.missing.to_a.sort.to_sentence} — no #{receipt.currency.code} rate on file yet.",
             size: 8, color: SAND
  end

  def rule(pdf, dashed: false)
    pdf.stroke_color "D1D5DB"
    pdf.line_width 0.75
    pdf.dash(3) if dashed
    pdf.stroke_horizontal_rule
    pdf.undash
    pdf.move_down 8
  end
end
