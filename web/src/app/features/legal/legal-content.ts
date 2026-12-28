/**
 * The privacy policy and the terms, as shown at /privacy and /terms (the app opens the same pages).
 * Written to match what ProLink actually does; have a lawyer review them before release.
 * {operator} and {email} are filled in from SITE_LINKS.
 */
export interface LegalSection {
  id: string;
  heading: string;
  /** a string is a paragraph, a string[] is a bulleted list */
  blocks: (string | string[])[];
}

export interface LegalDoc {
  title: string;
  updated: string;
  intro: string;
  sections: LegalSection[];
}

const UPDATED = '6 December 2026';

export const PRIVACY: LegalDoc = {
  title: 'Privacy Policy',
  updated: UPDATED,
  intro:
    'This policy explains what personal data ProLink collects, why, who can see it, and the choices you have. ' +
    'ProLink is a career consultation and professional networking platform: it connects job seekers with verified ' +
    'professionals ("referrers") who review their CV, give professional guidance, and refer them to their own company ' +
    'when they are a strong match.',
  sections: [
    {
      id: 'who-we-are',
      heading: '1. Who we are',
      blocks: [
        'ProLink (the app and the website) is operated by {operator} ("we", "us"). You can reach us about privacy at {email}.',
      ],
    },
    {
      id: 'what-we-collect',
      heading: '2. What we collect',
      blocks: [
        'What you give us:',
        [
          'Account: your name and email address from Google or Apple when you sign in, your username, and the nickname you choose.',
          'Job seekers: your CV (files or links), the fields and job categories you are interested in, your skills, the companies and roles you follow, and your professional photo.',
          'Referrers: your company and role, your LinkedIn profile link and the verification message you send us, an optional anonymous photo and nickname, your offers and consultation fees, and your payout details (InstaPay number and account name).',
          'What you send through ProLink: referral requests, chat messages and attachments, payment proofs and references, reports, and interview confirmations or disputes.',
        ],
        'What we collect automatically:',
        [
          'Technical data needed to run and protect the service: IP address, device type, sign-in sessions, and the times of your requests.',
          'If you turn on notifications, a notification token for your device.',
          'Your app settings (such as light or dark theme) are stored on your own device.',
        ],
        'What we do not collect: your precise location, your phone contacts, or advertising identifiers. ProLink has no ads and no advertising or analytics trackers, and we never receive card numbers.',
      ],
    },
    {
      id: 'how-we-use',
      heading: '3. How we use your data',
      blocks: [
        [
          'To run the service: show offers, send and manage consultation and referral requests, chats, interview updates and consultation fee payments.',
          'To verify referrers: our admins check that a referrer really works at the company they list, using their LinkedIn profile.',
          'To protect privacy: we keep referrers anonymous when they choose, and we automatically hide phone numbers, emails and other contact details in chat.',
          'To keep records of consultation fees and commissions, and to settle disputes.',
          'To keep ProLink safe: review reports, block abusive accounts, prevent fraud, and limit repeated attempts.',
          'To send you emails and notifications about your account and your requests.',
          'To meet our legal obligations.',
        ],
        'We do not sell your personal data, and we do not use it for advertising.',
      ],
    },
    {
      id: 'who-sees-what',
      heading: '4. Who can see your data',
      blocks: [
        [
          'Referrers you send a request to see your profile, CV and what you send with the request.',
          'Job seekers see a referrer\'s public profile. If a referrer chooses to stay anonymous, job seekers see only their nickname and anonymous photo, never their name, photo or LinkedIn profile.',
          'Chat messages are seen only by the two people in the chat, and by our admins when a report or dispute needs it.',
          'Our admins see what they need to verify referrers, confirm payments, and handle reports and disputes.',
          'Service providers that help us run ProLink: hosting and file storage, email delivery, Google and Apple sign-in, and (if notifications are on) Google Firebase or Apple push notifications. They may only use the data to provide their service to us.',
          'Authorities, when the law requires it or to protect the rights and safety of our users.',
        ],
      ],
    },
    {
      id: 'payments',
      heading: '5. Payments',
      blocks: [
        'Consultation fees are paid by bank transfer (InstaPay), either directly from the job seeker to the referrer or through ProLink, as shown in the app. ProLink does not process card payments. We keep the amount, the reference and the proof you upload, and the InstaPay details referrers give us so they can be paid.',
      ],
    },
    {
      id: 'retention',
      heading: '6. How long we keep data',
      blocks: [
        'We keep your data while your account is open. Sign-in sessions expire after 30 days without use.',
        'When you delete your account, we erase what identifies you: your email, username, password, Google and Apple links, LinkedIn link, names, photos, nickname, InstaPay details, CV links, job alerts, notifications, devices and sessions. Past requests, chats and payments stay, without your identity, so the other person\'s history still makes sense and we can meet accounting and legal duties.',
      ],
    },
    {
      id: 'delete-account',
      heading: '7. Deleting your account',
      blocks: [
        'You can delete your account at any time in the app: open your Profile and tap "Delete account". Referrals that are already under way (referred, interview or payment) must be finished or closed first.',
        'If you can\'t use the app, email us at {email} from the address on your account and ask us to delete it. We will confirm and do it within 30 days.',
      ],
    },
    {
      id: 'your-rights',
      heading: '8. Your rights',
      blocks: [
        'Under Egypt\'s Personal Data Protection Law (Law No. 151 of 2020) and similar laws, you can ask to know what data we hold about you, get a copy, correct it, delete it, or object to how we use it. Most of this you can do yourself in your profile. For anything else, write to {email}.',
      ],
    },
    {
      id: 'security',
      heading: '9. Security',
      blocks: [
        'All traffic is encrypted (HTTPS). Passwords are stored only as secure hashes, files are private and opened through short-lived links, and access to personal data is limited to what each person needs. No system is perfectly secure, so please keep your sign-in account safe.',
      ],
    },
    {
      id: 'age',
      heading: '10. Age',
      blocks: ['ProLink is for people aged 18 and over. We do not knowingly collect data from anyone younger.'],
    },
    {
      id: 'transfers',
      heading: '11. Data outside your country',
      blocks: [
        'Some of our service providers, such as Google and Apple, may process data in other countries. When that happens, the data is protected under their own policies and the safeguards the law requires.',
      ],
    },
    {
      id: 'changes',
      heading: '12. Changes',
      blocks: [
        'We may update this policy. If the changes are important, we will tell you in the app or by email before they take effect.',
      ],
    },
    {
      id: 'contact',
      heading: '13. Contact',
      blocks: ['Questions about privacy: {email}.'],
    },
  ],
};

export const TERMS: LegalDoc = {
  title: 'Terms of Use',
  updated: '28 December 2026',
  intro:
    'These terms are the agreement between you and {operator} for using ProLink, the app and the website. ' +
    'By creating an account or using ProLink, you accept them. Please read them carefully.',
  sections: [
    {
      id: 'what-prolink-is',
      heading: '1. What ProLink is',
      blocks: [
        'ProLink is a career consultation and professional networking platform. It connects job seekers with verified professionals ("referrers") who provide a career consultation and referral service for open roles at their own company: they review the job seeker\'s CV, give professional guidance in chat and, when they judge the job seeker a strong match, refer them to their company\'s HR team (professional referral assistance).',
        'ProLink is not an employer and not a recruitment agency. We do not make hiring decisions, and we do not promise that anyone will get an interview or a job. Hiring decisions belong only to employers.',
      ],
    },
    {
      id: 'accounts',
      heading: '2. Your account',
      blocks: [
        [
          'You must be at least 18 and able to enter into a binding agreement.',
          'You sign in with Google or Apple. Keep that account secure; you are responsible for what happens in your ProLink account.',
          'One account per person. The information you give must be true and kept up to date.',
          'New accounts may need approval by our admins before they can use everything.',
        ],
      ],
    },
    {
      id: 'referrers',
      heading: '3. If you are a referrer',
      blocks: [
        [
          'You must really work at the company you list, and you must keep your profile true. We verify referrers through LinkedIn and may ask again at any time.',
          'You are responsible for following your employer\'s rules, including any policies on referrals, outside work, conflicts of interest and receiving payments. Where your employer requires it, tell them or get their approval. If your employer does not allow paid consultation or referrals, do not offer them on ProLink.',
          'Give honest advice, and refer only job seekers you genuinely believe are a good match. Never offer or pay anything to anyone at your company to influence a hiring decision.',
          'Use what job seekers share with you (their CV and messages) only for the consultation, and keep it confidential.',
          'You set your own consultation fee, which is shown to job seekers before they send a request.',
        ],
      ],
    },
    {
      id: 'job-seekers',
      heading: '4. If you are a job seeker',
      blocks: [
        [
          'Your CV and profile must be truthful and your own.',
          'You send requests using points. Points are free, refill daily and cannot be bought, sold or exchanged for money.',
          'Tell the truth when you confirm whether you got an interview.',
          'When your consultation fee becomes due, pay the agreed amount on time and upload the proof. Until you do, your points stay paused.',
        ],
      ],
    },
    {
      id: 'payments',
      heading: '5. Consultation fees, payments and commission',
      blocks: [
        'The consultation fee is what the job seeker pays for the referrer\'s professional service: the CV review, guidance and referral to their company. It becomes due only if the job seeker is selected for an interview with that company, as confirmed in the app, so job seekers pay only when the service has led to an interview invitation. The fee pays for the professional service; it does not buy an interview, a job or a hiring decision.',
        'In the app, on the website and in notifications, the consultation fee is simply called "the fee", and the consultation and referral service is called "help".',
        [
          'Payments are made by bank transfer (InstaPay), either directly to the referrer or through ProLink, as shown in the app. ProLink does not process card payments.',
          'ProLink charges referrers a commission on each paid consultation fee. The percentage is shown in the app before a referrer publishes an offer.',
          'Commission must be paid within the period shown in the app. While a commission is overdue, the referrer cannot accept new requests.',
          'Amounts are in Egyptian pounds unless the app shows otherwise. Each user is responsible for their own taxes.',
          'If there is a disagreement about whether an interview happened or a consultation fee was paid, either side can open a dispute, and our admins decide based on the evidence both sides give.',
        ],
      ],
    },
    {
      id: 'conduct',
      heading: '6. What is not allowed',
      blocks: [
        [
          'Fake profiles, impersonation, or false claims about where you work.',
          'Sharing phone numbers, emails or other contact details to move conversations or payments outside ProLink.',
          'Harassment, threats, discrimination, hateful or sexual content, or spam.',
          'Bribery or any attempt to influence a hiring decision improperly.',
          'Misusing other people\'s personal data, including copying or selling CVs.',
          'Breaking the law, or trying to break, overload or get around the security of ProLink.',
        ],
      ],
    },
    {
      id: 'reports',
      heading: '7. Reports, suspension and blocking',
      blocks: [
        'You can report a user or a conversation in the app. Our admins review reports and may warn, suspend or permanently block an account, cancel its open requests and return points to job seekers. We may also remove content that breaks these terms.',
      ],
    },
    {
      id: 'content',
      heading: '8. Your content',
      blocks: [
        'You keep ownership of what you upload and write. You allow us to store, show and process it only as needed to run ProLink, for example to show your CV to the referrers you contact.',
      ],
    },
    {
      id: 'names',
      heading: '9. Company names and trademarks',
      blocks: [
        'Company names appear on ProLink only to describe where referrers work. ProLink is not affiliated with, endorsed by or a partner of those companies, or of LinkedIn, unless we clearly say so. Their names and trademarks belong to their owners.',
      ],
    },
    {
      id: 'liability',
      heading: '10. Disclaimers and liability',
      blocks: [
        'ProLink is provided "as is". We work to keep it available and accurate, but we cannot guarantee that it will always work without interruption, or that every user will act as they should. Advice from referrers is their own opinion.',
        'As far as the law allows, we are not liable for indirect losses, for hiring decisions, or for what users do. Our total liability to you is limited to the commission ProLink received in connection with your account in the 12 months before the claim. Nothing in these terms limits liability that cannot be limited by law.',
      ],
    },
    {
      id: 'ending',
      heading: '11. Ending your account',
      blocks: [
        'You can delete your account at any time in the app (Profile → Delete account), once referrals under way are finished or closed. We may end or suspend accounts that break these terms. Amounts that are already due must still be paid.',
      ],
    },
    {
      id: 'changes',
      heading: '12. Changes to these terms',
      blocks: [
        'We may update these terms. If the changes are important, we will tell you in the app or by email before they take effect. If you keep using ProLink after that, you accept the new terms.',
      ],
    },
    {
      id: 'law',
      heading: '13. Governing law',
      blocks: [
        'These terms are governed by the laws of the Arab Republic of Egypt. Disputes go to the competent courts of Egypt, unless the law where you live gives you other rights.',
      ],
    },
    {
      id: 'contact',
      heading: '14. Contact',
      blocks: ['Questions about these terms: {email}.'],
    },
  ],
};
