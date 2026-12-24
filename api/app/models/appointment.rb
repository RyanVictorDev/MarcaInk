class Appointment < ApplicationRecord
  # O cliente conta onde e de que tamanho quer a tattoo ao marcar; ajuda o tatuador a orçar.
  TATTOO_PLACEMENTS = %w[braco antebraco mao perna panturrilha costas peito costela pescoco outro].freeze
  TATTOO_SIZES = %w[pequena media grande fechamento].freeze
  belongs_to :studio
  belongs_to :artist, class_name: "User"
  belongs_to :service
  has_many :notifications, dependent: :delete_all
  has_many :payments, dependent: :destroy

  attr_accessor :price_specified

  before_validation :set_cancel_token, on: :create
  before_validation :copy_list_price, on: :create
  after_create_commit :notify_team
  before_validation :set_ends_at, on: :create

  validates :starts_at, presence: true
  validates :status, inclusion: { in: %w[pending confirmed completed cancelled no_show] }
  validates :source, inclusion: { in: %w[public manual encaixe] }
  validates :fee_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 10_000_000 }, allow_nil: true
  validates :price_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 10_000_000 }, allow_nil: true
  validates :tattoo_placement, inclusion: { in: TATTOO_PLACEMENTS }, allow_blank: true
  validates :tattoo_size, inclusion: { in: TATTOO_SIZES }, allow_blank: true
  validate :customer_contact, on: :create

  scope :upcoming, -> { where(status: %w[pending confirmed]).where("starts_at >= ?", Time.current) }
  scope :for_range, ->(from, to) { where("starts_at < ? AND ends_at > ?", to, from) }
  scope :occupying, -> { where(status: %w[pending confirmed]) }
  # Falta ou cancelamento com multa que ainda não foi paga por inteiro.
  scope :with_open_fee, -> {
    where(status: %w[no_show cancelled]).where("appointments.fee_cents > 0")
      .where("appointments.fee_cents > COALESCE((SELECT SUM(p.amount_cents) FROM payments p WHERE p.appointment_id = appointments.id), 0)")
  }

  FEE_STATUSES = %w[no_show cancelled].freeze

  def self.conflicts_for(studio:, artist_id:, starts_at:, ends_at:, except_id: nil)
    scope = studio.appointments.occupying.where(artist_id: artist_id)
    scope = scope.where.not(id: except_id) if except_id
    scope.where("starts_at < ? AND ends_at > ?", ends_at, starts_at)
  end

  def paid_total_cents
    payments.loaded? ? payments.sum(&:amount_cents) : payments.sum(:amount_cents)
  end

  # Quanto falta pagar da multa (0 quando não há multa ou já foi paga).
  def open_fee_cents
    return 0 unless FEE_STATUSES.include?(status) && fee_cents.to_i.positive?

    [ fee_cents - paid_total_cents, 0 ].max
  end

  private

  def notify_team
    return unless source == "public"

    BookingNotifier.call(self)
  end

  def customer_contact
    self.customer_name = customer_name.to_s.strip.gsub(/\s+/, " ")
    self.customer_email = customer_email.to_s.strip.downcase
    self.customer_phone = ContactValidation.normalize_phone(customer_phone)
    self.notes = notes.to_s.strip.presence

    if (message = ContactValidation.person_name_error(customer_name))
      errors.add(:customer_name, message)
    end

    # Sem envio de e-mail ligado, o cliente do link pode deixar o e-mail em branco.
    if (source == "public" && MailSettings.configured?) || customer_email.present?
      if customer_email.blank?
        errors.add(:customer_email, "não pode ficar em branco")
      elsif !ContactValidation.email?(customer_email)
        errors.add(:customer_email, "precisa ser completo, como nome@email.com")
      end
    else
      self.customer_email = nil
    end

    if (message = ContactValidation.phone_error(customer_phone))
      errors.add(:customer_phone, message)
    end

    errors.add(:notes, "pode ter no máximo 500 caracteres") if notes.present? && notes.length > 500
  end

  def set_cancel_token
    self.cancel_token ||= SecureRandom.urlsafe_base64(24)
  end

  def copy_list_price
    return if price_specified
    return if price_cents.present? || service.nil? || service.price_from_cents.to_i.zero?

    self.price_cents = service.price_from_cents
  end

  def set_ends_at
    return if ends_at.present? || service.nil? || starts_at.nil?

    total = service.duration_minutes + (studio&.buffer_minutes || 0)
    self.ends_at = starts_at + total.minutes
  end
end
