class AvailabilityService
  SLOT_STEP = 30.minutes

  def initialize(studio:, artist:, service:, from_date:, to_date:)
    @studio = studio
    @artist = artist
    @service = service
    @from_date = from_date.to_date
    @to_date = to_date.to_date
    @zone = ActiveSupport::TimeZone[studio.timezone] || Time.zone
    @hours = schedule_for(studio, artist).group_by(&:day_of_week)
    closures = studio.closed_days.where(day: @from_date..@to_date).to_a
    @closed_days = closures.select(&:all_day?).map(&:day)
    @windows = closures.reject(&:all_day?).group_by(&:day)
    @busy = nil
  end

  def slots
    return [] unless @service && @artist

    duration = @service.duration_minutes.minutes + @studio.buffer_minutes.minutes
    earliest = @zone.now + @studio.min_booking_hours.hours
    results = []

    (@from_date..@to_date).each do |date|
      windows = hours_for(date)
      next if windows.empty?

      windows.each do |window|
        cursor = window.begin
        while cursor + duration <= window.end
          slot_start = cursor
          slot_end = slot_start + duration
          if slot_start >= earliest && slot_free?(slot_start, slot_end)
            results << {
              starts_at: slot_start.iso8601,
              ends_at: slot_end.iso8601,
              label: slot_start.strftime("%d/%m %H:%M")
            }
          end
          cursor += SLOT_STEP
        end
      end
    end

    results
  end

  private

  def schedule_for(studio, artist)
    studio_hours = studio.working_hours.where(artist_id: nil)
    return studio_hours if studio_hours.exists?

    own = studio.working_hours.where(artist_id: artist.id)
    return own if own.exists?

    # Funcionamento still shows these rows when the studio never saved its own hours.
    # A tatuador added later has none, so they follow that same weekly schedule.
    studio.working_hours.where.not(artist_id: nil).order(:artist_id, :id).to_a
      .group_by(&:day_of_week).values.map(&:first)
  end

  def hours_for(date)
    return [] if @closed_days.include?(date)

    rows = @hours[date.wday] || []
    return [] if rows.empty?

    rows.map do |row|
      start_t = @zone.local(date.year, date.month, date.day, row.opens_at.hour, row.opens_at.min)
      end_t = @zone.local(date.year, date.month, date.day, row.closes_at.hour, row.closes_at.min)
      start_t...end_t
    end
  end

  def slot_free?(start_t, end_t)
    return false if closure_overlaps?(start_t, end_t)

    busy_ranges.none? { |busy_start, busy_end| busy_start < end_t && busy_end > start_t }
  end

  # Carrega de uma vez as sessões e bloqueios do período, em vez de duas
  # consultas por slot.
  def busy_ranges
    @busy ||= begin
      range_start = @zone.local(@from_date.year, @from_date.month, @from_date.day) - 1.day
      range_end = @zone.local(@to_date.year, @to_date.month, @to_date.day) + 2.days
      appointments = @studio.appointments.occupying.where(artist_id: @artist.id)
        .for_range(range_start, range_end).pluck(:starts_at, :ends_at)
      blocks = @studio.blocks.where(artist_id: @artist.id)
        .where("starts_at < ? AND ends_at > ?", range_end, range_start).pluck(:starts_at, :ends_at)
      appointments + blocks
    end
  end

  def closure_overlaps?(start_t, end_t)
    day = start_t.to_date
    Array(@windows[day]).any? do |window|
      cut_start = @zone.local(day.year, day.month, day.day, window.starts_at.hour, window.starts_at.min)
      cut_end = @zone.local(day.year, day.month, day.day, window.ends_at.hour, window.ends_at.min)
      start_t < cut_end && end_t > cut_start
    end
  end
end
