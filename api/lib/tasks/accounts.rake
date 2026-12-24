namespace :accounts do
  desc "Mostra um link de 30 minutos para trocar a senha. Uso: bin/rails 'accounts:reset_link[email@exemplo.com]'"
  task :reset_link, [ :email ] => :environment do |_task, args|
    email = args[:email].to_s.downcase.strip
    users = User.where(active: true).where("LOWER(email) = ?", email).includes(:studio)
    abort "Nenhuma conta ativa com esse e-mail." if email.blank? || users.empty?

    users.each do |user|
      token = CGI.escape(user.generate_token_for(:password_reset))
      puts "#{user.studio.name}: #{MailSettings.web_origin}/redefinir-senha?token=#{token}"
    end
  end
end
