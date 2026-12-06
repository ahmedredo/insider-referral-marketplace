package com.insider.referral.mail;

import java.nio.charset.StandardCharsets;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnMissingBean;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.mail.javamail.MimeMessageHelper;
import org.springframework.web.util.HtmlUtils;

/** Sends one email (account emails: confirm address, reset password). */
public interface Mailer {
    void send(String to, String subject, String text, String html);

    /** A plain branded email with one button. */
    static String html(String title, String body, String buttonLabel, String url) {
        String button = url == null ? "" : """
                <p style="margin:24px 0 0"><a href="%s" style="background:#0f6b5c;color:#fff;text-decoration:none;
                padding:10px 22px;border-radius:8px;font-weight:600;display:inline-block">%s</a></p>"""
                .formatted(HtmlUtils.htmlEscape(url), HtmlUtils.htmlEscape(buttonLabel));
        return """
                <!doctype html>
                <html lang="en"><body style="margin:0;background:#f6f7f9;font-family:Inter, Arial, sans-serif;color:#16181d">
                <table role="presentation" width="100%%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:24px 12px">
                <table role="presentation" width="560" cellpadding="0" cellspacing="0" style="max-width:560px;background:#fff;
                border:1px solid #e3e6eb;border-radius:12px"><tr><td style="padding:28px;text-align:left">
                <div style="font-weight:700;color:#0f6b5c;margin-bottom:16px">ProLink</div>
                <h1 style="font-size:20px;margin:0 0 10px">%s</h1>
                <p style="font-size:15px;line-height:1.6;margin:0">%s</p>%s
                </td></tr></table></td></tr></table></body></html>"""
                .formatted(HtmlUtils.htmlEscape(title), HtmlUtils.htmlEscape(body), button);
    }

    @Configuration
    class Config {
        private static final Logger log = LoggerFactory.getLogger(Mailer.class);

        /** SMTP when app.mail.enabled=true; otherwise the email is dropped (logged without its links). */
        @Bean
        @ConditionalOnMissingBean(Mailer.class)
        Mailer mailer(ObjectProvider<JavaMailSender> smtp, @Value("${app.mail.enabled:false}") boolean enabled,
                      @Value("${app.mail.from:no-reply@insider-referral.local}") String from) {
            if (!enabled) {
                return (to, subject, text, html) -> log.warn("Mail is off (app.mail.enabled=false): not sent \"{}\" to {}", subject, to);
            }
            return (to, subject, text, html) -> {
                try {
                    JavaMailSender sender = smtp.getObject();
                    var m = sender.createMimeMessage();
                    var h = new MimeMessageHelper(m, true, StandardCharsets.UTF_8.name());
                    h.setFrom(from);
                    h.setTo(to);
                    h.setSubject(subject);
                    h.setText(text, html);
                    sender.send(m);
                } catch (Exception e) {
                    log.warn("Email \"{}\" to {} failed", subject, to, e);
                }
            };
        }
    }
}
