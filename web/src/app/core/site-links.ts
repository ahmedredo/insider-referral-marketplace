/** Public links shown on the home page (the app download page). A blank LinkedIn link hides its card. */
export const SITE_LINKS = {
  /** The Android app on Google Play (the id is the app's applicationId). */
  googlePlay: 'https://play.google.com/store/apps/details?id=com.prolinkcareers.app',
  /** The iPhone app on the App Store. Keep /eg/: without it the link is a 404 (the app isn't in the US store). */
  appStore: 'https://apps.apple.com/eg/app/prolink-careers/id6847075842',
  /** The company page on LinkedIn, e.g. https://www.linkedin.com/company/your-page */
  linkedin: 'https://www.linkedin.com/company/prolink-eg/',
  /**
   * Who runs ProLink and how to reach them, shown in the privacy policy and terms. TODO once the company is
   * registered: put its legal name in `operator`. A blank email would show a visible placeholder.
   */
  operator: 'ProLink',
  supportEmail: 'prolinkapp.support@gmail.com',
};
