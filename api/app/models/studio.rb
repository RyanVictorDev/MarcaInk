class Studio < ApplicationRecord
  has_many :users, dependent: :destroy
  has_many :services, dependent: :destroy
  has_many :working_hours, dependent: :destroy
  has_many :closed_days, dependent: :destroy
  has_many :blocks, dependent: :destroy
  has_many :appointments, dependent: :destroy
  has_many :payments, dependent: :destroy
  has_many :audit_events, dependent: :delete_all
  has_many :notifications, dependent: :delete_all

  validates :name, :slug, presence: true
  validates :slug, uniqueness: { message: "já está em uso" },
    format: { with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/, message: "só pode ter letras minúsculas, números e hífen" },
    length: { in: 3..40 }
  validates :cancellation_policy, length: { maximum: 800 }, allow_blank: true
  validates :cancellation_hours, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 720 }
  validates :buffer_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 240 }
  validates :min_booking_hours, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 720 }
  validate { errors.add(:timezone, "não é um fuso válido") unless ActiveSupport::TimeZone[timezone.to_s] }
  validate :studio_details

  before_validation :normalize_slug

  PLANS = %w[solo studio pro].freeze

  validates :plan, inclusion: { in: PLANS }
  validates :pending_plan, inclusion: { in: PLANS }, allow_nil: true

  RENEWAL_GRACE_DAYS = 5
  # Depois de uma cobrança que falhou, o link segue no ar por esses dias enquanto o dono resolve.
  PAST_DUE_GRACE_DAYS = 7

  def subscription_active?
    case subscription_status
    # Se o aviso de cobrança da AbacatePay se perder, o plano não fica liberado para sempre:
    # depois do fim do período ainda há alguns dias de tolerância.
    when "active" then current_period_end.nil? || current_period_end >= Date.current - RENEWAL_GRACE_DAYS
    when "trialing" then trial_ends_at.nil? || trial_ends_at > Time.current
    when "past_due" then past_due_since.present? && Time.current < past_due_deadline
    # Cancelou: segue com acesso até o fim do período que já pagou.
    when "cancelled" then current_period_end.present? && current_period_end >= Date.current
    else false
    end
  end

  def past_due_deadline
    past_due_since && past_due_since + PAST_DUE_GRACE_DAYS.days
  end

  def account_owner
    users.where(account_owner: true, active: true).first
  end

  def artists
    users.artists
  end

  # No teste grátis o estúdio testa com a equipe toda que o plano Studio permite.
  TRIAL_ARTIST_LIMIT = 5

  def artist_limit
    return TRIAL_ARTIST_LIMIT if subscription_status == "trialing" && plan == "solo"

    case plan
    when "studio" then 5
    when "pro" then nil
    else 1
    end
  end

  # Quem aparece no link para o cliente marcar. Se a equipe passou do limite do plano,
  # ficam os primeiros cadastrados (o dono primeiro); os outros continuam no sistema,
  # com a agenda deles, mas saem do link até o plano mudar.
  def online_artists
    ordered = artists.order(account_owner: :desc, created_at: :asc, id: :asc)
    return ordered unless artist_limit

    # A seleção vai numa subconsulta: com limit direto, um find(id) acharia qualquer um da equipe.
    artists.where(id: ordered.limit(artist_limit).select(:id)).order(account_owner: :desc, created_at: :asc, id: :asc)
  end

  def paused_artists
    return artists.none unless artist_limit

    artists.where.not(id: online_artists.select(:id))
  end

  def artist_limit_reached?
    limit = artist_limit
    limit.present? && artists.count >= limit
  end

  def artist_limit_message
    return if artist_limit.nil?

    if subscription_status == "trialing" && plan == "solo"
      "No teste grátis dá para cadastrar até #{TRIAL_ARTIST_LIMIT} tatuadores. Para mais gente, escolha o plano Pro."
    elsif plan == "studio"
      "O plano Studio inclui até 5 tatuadores. O plano Pro libera a equipe inteira."
    else
      "O plano Solo inclui 1 tatuador. Para incluir mais gente, mude para Studio ou Pro."
    end
  end

  private

  def normalize_slug
    self.slug = slug.to_s.downcase.strip.gsub(/[^a-z0-9-]/, "-").squeeze("-").gsub(/\A-|-\z/, "") if slug.present?
    self.phone = ContactValidation.normalize_phone(phone) if phone.present?
    return if instagram.blank?

    handle = instagram.to_s.strip.sub(%r{\Ahttps?://(?:www\.)?instagram\.com/}i, "").delete_prefix("@").split("/").first.to_s
    self.instagram = handle.present? ? "@#{handle}" : nil
  end

  def studio_details
    if name.present? && (message = ContactValidation.place_name_error(name))
      errors.add(:name, message)
    end

    if phone.present?
      message = ContactValidation.phone_error(phone)
      errors.add(:phone, message) if message
    end

    return if instagram.blank?
    errors.add(:instagram, "deve ser um @ válido") unless instagram.match?(/\A@[A-Za-z0-9._]{1,30}\z/)
  end
end
