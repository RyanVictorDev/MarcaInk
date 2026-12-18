class PasswordResetMailer < ApplicationMailer
  def reset_links(email, links)
    @links = links
    mail(
      to: email,
      subject: "Crie uma senha nova no MarcaInk"
    )
  end
end
