class AuditLogger
  def self.record!(studio:, action:, subject:, summary:, user: nil, metadata: {})
    AuditEvent.create!(
      studio: studio,
      user: user,
      action: action,
      subject_type: subject.class.name,
      subject_id: subject.id,
      summary: summary,
      metadata: metadata
    )
  end

  def self.when(time, studio)
    zone = ActiveSupport::TimeZone[studio.timezone] || Time.zone
    time.in_time_zone(zone).strftime("%d/%m %H:%M")
  end
end
