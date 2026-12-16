package com.insider.referral.payment;

import org.springframework.stereotype.Component;

import com.insider.referral.profile.ReferrerProfile;
import com.insider.referral.profile.ReferrerProfile.PayoutMode;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

/**
 * How the candidate pays (spec 8). MVP: manual InstaPay transfer + screenshot.
 * A gateway (e.g. Paymob) implements this to return a checkout URL and confirm payments by webhook.
 */
public interface PaymentProvider {
    String name();

    /** Instructions shown to the candidate (payer) only. */
    PaymentInstructions instructionsFor(Payment payment, ReferrerProfile referrer);

    /** The platform's own InstaPay account (via-platform payments, and the commission referrers send us). */
    PaymentInstructions platformInstructions();

    /**
     * {@code payToName}: the name InstaPay shows for that account, for the payer to check before sending.
     * {@code payLink}: InstaPay's payment link for that account, when there is one; opens InstaPay with it filled in.
     * {@code payTo} is null when the account isn't set up yet.
     */
    record PaymentInstructions(String method, String payTo, String payToName, String checkoutUrl, String payLink) {}

    @Component
    class ManualInstapay implements PaymentProvider {
        private final SettingsService settings;

        public ManualInstapay(SettingsService settings) { this.settings = settings; }

        @Override
        public String name() { return "MANUAL_INSTAPAY"; }

        @Override
        public PaymentInstructions instructionsFor(Payment payment, ReferrerProfile referrer) {
            if (payment.getMode() != PayoutMode.DIRECT) return platformInstructions();
            // shown only at payment time (spec 13)
            return new PaymentInstructions("INSTAPAY", blankToNull(referrer.getInstapayNumber()),
                    blankToNull(referrer.getInstapayName()), null, null);
        }

        @Override
        public PaymentInstructions platformInstructions() {
            String name = blankToNull(settings.get(SettingKey.PLATFORM_INSTAPAY_NAME));
            return new PaymentInstructions("INSTAPAY", blankToNull(settings.get(SettingKey.PLATFORM_INSTAPAY)),
                    name == null ? null : name.toUpperCase(java.util.Locale.ROOT),   // saved before names were checked
                    null, blankToNull(settings.get(SettingKey.PLATFORM_INSTAPAY_LINK)));
        }

        private static String blankToNull(String s) {
            return s == null || s.isBlank() ? null : s.trim();
        }
    }
}
