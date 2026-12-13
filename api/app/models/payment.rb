class Payment < ApplicationRecord
  METHODS = %w[pix cash credit debit other].freeze
  LABELS = {
    "pix" => "Pix",
    "cash" => "Dinheiro",
    "credit" => "Crédito",
    "debit" => "Débito",
    "other" => "Outro"
  }.freeze

  belongs_to :studio
  belongs_to :appointment
  belongs_to :user, optional: true

  validates :method, inclusion: { in: METHODS }
  validates :amount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 100_000_000 }
  validates :note, length: { maximum: 80 }, allow_blank: true
  validates :paid_at, presence: true

  before_validation :normalize_note

  def self.label(method)
    LABELS[method] || method
  end

  private

  def normalize_note
    self.note = note.to_s.strip.presence
  end
end
