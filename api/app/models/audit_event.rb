class AuditEvent < ApplicationRecord
  self.record_timestamps = false

  belongs_to :studio
  belongs_to :user, optional: true

  validates :action, :subject_type, :subject_id, :summary, presence: true

  before_create { self.created_at ||= Time.current }
end
