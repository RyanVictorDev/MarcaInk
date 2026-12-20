namespace :billing do
  desc "Manda ao dono os avisos de fim de teste, cobrança que falhou e link pausado"
  task notify: :environment do
    sent = BillingNotifier.run
    puts "Avisos de plano enviados: #{sent}"
  end
end
