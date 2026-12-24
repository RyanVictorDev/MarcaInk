class Service < ApplicationRecord
  belongs_to :studio
  has_many :appointments, dependent: :restrict_with_error

  validates :name, :kind, :duration_minutes, presence: true
  validates :name, length: { in: 3..80 }
  validates :kind, inclusion: { in: %w[consultation session touch_up] }
  validates :duration_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 15, less_than_or_equal_to: 720 }
  validates :price_from_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 10_000_000 }

  # Dois serviços iguais no link confundem o cliente. Os excluídos não contam, e quem já tinha
  # nome repetido segue podendo editar preço e duração.
  validate :name_not_repeated, if: -> { active? && (name_changed? || active_changed?) }

  normalizes :name, with: ->(name) { name.squish }

  scope :active, -> { where(active: true) }

  private

  def name_not_repeated
    return if studio.nil? || name.blank?

    repeated = studio.services.active.where.not(id: id).where("lower(name) = lower(?)", name).exists?
    errors.add(:name, "já está em uso por outro serviço") if repeated
  end
end
