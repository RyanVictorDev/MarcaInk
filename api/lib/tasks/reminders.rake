namespace :reminders do
  desc "Manda o lembrete de quem tem horário nas próximas 24 horas (rodar a cada 15 minutos)"
  task send: :environment do
    sent = AppointmentReminder.run
    puts "Lembretes enviados: #{sent}"
    done = AutoCompletion.run
    puts "Baixas automáticas: #{done}"
    digests = AutoCompletionDigest.run
    puts "E-mails de conferência: #{digests}"
  end
end
