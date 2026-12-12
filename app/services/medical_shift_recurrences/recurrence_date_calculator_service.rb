# frozen_string_literal: true

module MedicalShiftRecurrences
  class RecurrenceDateCalculatorService
    STEP_DAYS = { "weekly" => 7, "biweekly" => 14 }.freeze

    def initialize(recurrence)
      @recurrence = recurrence
    end

    def dates_until(target_date)
      return [] if @recurrence.deleted_at.present?

      dates = []
      current_date = starting_point
      end_date = effective_end_date(target_date)

      while current_date && current_date <= end_date
        dates << current_date
        current_date = next_occurrence(current_date)

        break if dates.size > 365 # Safety
      end

      dates
    end

    private

    # Always resumes on the recurrence's own grid (anchored on the first
    # occurrence after start_date), so a last_generated_until that does not
    # fall on that grid - e.g. one that stored the generation horizon instead
    # of the last generated date - can never shift the weekday or the
    # biweekly parity of the dates that follow.
    def starting_point
      first_occurrence = first_occurrence_after_start_date
      last_generated = @recurrence.last_generated_until

      return first_occurrence unless first_occurrence && last_generated && last_generated >= first_occurrence

      first_occurrence_after(last_generated, first_occurrence)
    end

    # Walks the grid from its anchor (a few hundred steps at most for
    # recurrences years old), so every frequency shares next_occurrence.
    def first_occurrence_after(date, first_occurrence)
      current = first_occurrence
      current = next_occurrence(current) while current && current <= date
      current
    end

    # This is the anchor of the weekly/biweekly grid (see #starting_point):
    # changing it shifts the dates - and the biweekly parity - of every
    # existing recurrence.
    def first_occurrence_after_start_date
      start_date = @recurrence.start_date
      frequency = @recurrence.frequency

      return find_next_month_day_after(start_date, @recurrence.day_of_month) if frequency == "monthly_fixed_day"

      find_next_weekday_after(start_date, @recurrence.day_of_week, STEP_DAYS.fetch(frequency))
    end

    # When from_date already is the target weekday it is skipped (the base
    # shift is created on its own), jumping a full step (7 or 14 days);
    # otherwise returns the next target weekday.
    def find_next_weekday_after(from_date, target_wday, step)
      return from_date + step.days if from_date.wday == target_wday

      from_date + ((target_wday - from_date.wday) % 7).days
    end

    def find_next_month_day_after(from_date, target_day)
      # Se é o dia correto no mês atual, pula para o próximo mês
      if from_date.day == target_day && month_has_day?(from_date, target_day)
        return next_month_with_day(from_date, target_day)
      end

      # Tenta no mês atual primeiro
      return from_date.change(day: target_day) if from_date.day < target_day && month_has_day?(from_date, target_day)

      # Se não, próximo mês
      next_month_with_day(from_date, target_day)
    end

    def next_occurrence(from_date)
      frequency = @recurrence.frequency
      return next_month_with_day(from_date, @recurrence.day_of_month) if frequency == "monthly_fixed_day"

      from_date + STEP_DAYS.fetch(frequency).days
    end

    def next_month_with_day(from_date, target_day)
      current = from_date.next_month.beginning_of_month

      12.times do
        return current.change(day: target_day) if month_has_day?(current, target_day)

        current = current.next_month
      end

      nil
    end

    def month_has_day?(date, day)
      day <= date.end_of_month.day
    end

    def effective_end_date(target_date)
      dates = [target_date]
      dates << @recurrence.end_date if @recurrence.end_date.present?
      dates.min
    end
  end
end
