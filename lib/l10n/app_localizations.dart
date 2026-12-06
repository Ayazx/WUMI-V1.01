import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ur.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ur'),
  ];

  /// Application name displayed in app bar and splash screen
  ///
  /// In en, this message translates to:
  /// **'Wumi Health'**
  String get appName;

  /// Application title used in MaterialApp.title
  ///
  /// In en, this message translates to:
  /// **'Wumi Health'**
  String get appTitle;

  /// Title of the kDebugMode-gated debug menu screen
  ///
  /// In en, this message translates to:
  /// **'Developer Debug Menu'**
  String get debugMenuTitle;

  /// Subtitle instruction on the debug menu screen
  ///
  /// In en, this message translates to:
  /// **'Select a role to jump to its shell'**
  String get debugMenuSubtitle;

  /// Label for the Patient role
  ///
  /// In en, this message translates to:
  /// **'Patient'**
  String get rolePatient;

  /// Label for the Doctor role
  ///
  /// In en, this message translates to:
  /// **'Doctor'**
  String get roleDoctor;

  /// Label for the Nurse / Head Nurse role
  ///
  /// In en, this message translates to:
  /// **'Nurse'**
  String get roleNurse;

  /// Label for the Lab Technician role
  ///
  /// In en, this message translates to:
  /// **'Lab Technician'**
  String get roleLab;

  /// Label for the Pharmacist role
  ///
  /// In en, this message translates to:
  /// **'Pharmacist'**
  String get rolePharmacist;

  /// Label for the Clinic / Hospital Admin role
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get roleAdmin;

  /// Label for the Super Admin (platform-wide) role
  ///
  /// In en, this message translates to:
  /// **'Super Admin'**
  String get roleSuperAdmin;

  /// Button label in debug menu to navigate directly to a screen
  ///
  /// In en, this message translates to:
  /// **'Jump to screen'**
  String get jumpToScreen;

  /// Badge or label showing how many offline actions are queued for sync
  ///
  /// In en, this message translates to:
  /// **'Pending actions: {count}'**
  String pendingActions(int count);

  /// Title of the home / landing screen
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get homeTitle;

  /// Tooltip or label for the dark mode toggle button
  ///
  /// In en, this message translates to:
  /// **'Toggle dark mode'**
  String get darkModeToggle;

  /// Title of the Phase 0 outbox demonstration screen
  ///
  /// In en, this message translates to:
  /// **'Outbox Demonstrator'**
  String get outboxDemoTitle;

  /// Button label to insert a test entry into the offline outbox
  ///
  /// In en, this message translates to:
  /// **'Enqueue test action'**
  String get outboxEnqueueAction;

  /// Live counter showing how many outbox entries have status=pending
  ///
  /// In en, this message translates to:
  /// **'Pending: {count}'**
  String outboxPendingCount(int count);

  /// Button label to pause the outbox replay service (simulates being offline)
  ///
  /// In en, this message translates to:
  /// **'Simulate offline'**
  String get outboxSimulateOffline;

  /// Section header for the pre-seeded per-role login accounts in the debug menu (DF-03)
  ///
  /// In en, this message translates to:
  /// **'Seed Accounts'**
  String get seedAccountsTitle;

  /// Section header for the debug-only theme-variant switcher (DF-15)
  ///
  /// In en, this message translates to:
  /// **'Theme Variant'**
  String get debugMenuThemeTitle;

  /// Native palette paired to the Wumi website in light and dark mode.
  ///
  /// In en, this message translates to:
  /// **'Clinic Paper / Lagoon Ink'**
  String get themeWumiHealth;

  /// No description provided for @homeCareTeam.
  ///
  /// In en, this message translates to:
  /// **'Messages, referrals and care plans'**
  String get homeCareTeam;

  /// No description provided for @homeHealthDocuments.
  ///
  /// In en, this message translates to:
  /// **'Health insights and documents'**
  String get homeHealthDocuments;

  /// No description provided for @homeFamilyMedicines.
  ///
  /// In en, this message translates to:
  /// **'Family care and medicines'**
  String get homeFamilyMedicines;

  /// Heading clarifying counts refer to the latest loaded timeline entries.
  ///
  /// In en, this message translates to:
  /// **'Recent health records'**
  String get homeRecentOverview;

  /// Label for the Sky Clinical theme variant (the default)
  ///
  /// In en, this message translates to:
  /// **'Sky Clinical'**
  String get themeSkyClinical;

  /// Label for the Teal · Navy · Gold theme variant
  ///
  /// In en, this message translates to:
  /// **'Teal · Navy · Gold'**
  String get themeTealNavyGold;

  /// Label for the Cyan · Peach theme variant
  ///
  /// In en, this message translates to:
  /// **'Cyan · Peach'**
  String get themeCyanPeach;

  /// Login screen primary action / title
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get authSignIn;

  /// Registration screen primary action / title
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get authCreateAccount;

  /// Link from the login screen to the password-reset flow
  ///
  /// In en, this message translates to:
  /// **'Forgot password?'**
  String get authForgotPassword;

  /// Reset-password screen title / primary action
  ///
  /// In en, this message translates to:
  /// **'Reset password'**
  String get authResetPassword;

  /// Email-verification screen title (6-digit code entry)
  ///
  /// In en, this message translates to:
  /// **'Verify your email'**
  String get authVerifyEmail;

  /// Label for the 6-digit email verification code field
  ///
  /// In en, this message translates to:
  /// **'Verification code'**
  String get authEmailCode;

  /// Button label to submit the email verification code
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get authVerify;

  /// Button label to request a new verification code
  ///
  /// In en, this message translates to:
  /// **'Resend code'**
  String get authResendCode;

  /// Countdown shown on the disabled resend button
  ///
  /// In en, this message translates to:
  /// **'Resend in {seconds}s'**
  String authResendIn(int seconds);

  /// Title of the read-only holding screen for pending staff (D-34)
  ///
  /// In en, this message translates to:
  /// **'Awaiting approval'**
  String get authAwaitingApproval;

  /// Explanatory body text on the awaiting-approval holding screen
  ///
  /// In en, this message translates to:
  /// **'Your account is pending review by an administrator. You\'ll get access as soon as it\'s approved.'**
  String get authAwaitingApprovalBody;

  /// Label for the optional staff registration-code field on the register screen
  ///
  /// In en, this message translates to:
  /// **'Staff registration code'**
  String get authStaffCodeField;

  /// Helper text under the staff registration-code field
  ///
  /// In en, this message translates to:
  /// **'If your organization gave you a code, enter it to join with the right role.'**
  String get authStaffCodeHelper;

  /// PDPB explicit-consent checkbox label at registration (D-35)
  ///
  /// In en, this message translates to:
  /// **'I agree to the processing of my health data'**
  String get authConsentLabel;

  /// Link to the privacy notice shown next to the consent checkbox
  ///
  /// In en, this message translates to:
  /// **'Privacy notice'**
  String get authConsentLink;

  /// Sign-out action label
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get authSignOut;

  /// Title of the sign-out confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Sign out?'**
  String get authSignOutConfirm;

  /// Body of the sign-out confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'You\'ll need to sign in again to access your records.'**
  String get authSignOutConfirmBody;

  /// Confirm button label in the sign-out dialog
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get authSignOutCTA;

  /// Generic, enumeration-safe sign-in failure message (D-45)
  ///
  /// In en, this message translates to:
  /// **'Invalid email or password.'**
  String get authInvalidCredentials;

  /// Message shown when the brute-force throttle is engaged (D-44)
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Please try again later.'**
  String get authTooManyAttempts;

  /// Message shown when an email verification code is wrong
  ///
  /// In en, this message translates to:
  /// **'That code isn\'t correct. Please check and try again.'**
  String get authCodeIncorrect;

  /// Post-signup message — identical for new and already-registered emails (M-4 enumeration-safe)
  ///
  /// In en, this message translates to:
  /// **'Check your email for a verification link.'**
  String get authCheckEmail;

  /// Sign-in screen title (UI-SPEC 1.2)
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get authWelcomeBack;

  /// Label for the email input field on auth screens
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get authEmailLabel;

  /// Label for the password input field on auth screens
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get authPasswordLabel;

  /// Label for the confirm-password input on register / reset screens
  ///
  /// In en, this message translates to:
  /// **'Confirm password'**
  String get authConfirmPasswordLabel;

  /// Accessible label for the show-password toggle
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get authShowPassword;

  /// Accessible label for the hide-password toggle
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get authHidePassword;

  /// Link from sign-in to the registration screen (UI-SPEC 1.2)
  ///
  /// In en, this message translates to:
  /// **'New here? Create an account'**
  String get authNewHereCreateAccount;

  /// Lockout message showing the backoff duration (D-44), never the reason
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Try again in {duration}, or reset your password.'**
  String authLockedOut(String duration);

  /// Offline banner on auth screens that require connectivity (P2)
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — connect to sign in.'**
  String get authOfflineSignIn;

  /// Validation message when the email field is empty
  ///
  /// In en, this message translates to:
  /// **'Enter your email.'**
  String get authEmailRequired;

  /// Validation message when the email format is invalid
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address.'**
  String get authEmailInvalid;

  /// Validation message when the password field is empty
  ///
  /// In en, this message translates to:
  /// **'Enter your password.'**
  String get authPasswordRequired;

  /// Register screen title (UI-SPEC 1.3)
  ///
  /// In en, this message translates to:
  /// **'Create your account'**
  String get authCreateAccountTitle;

  /// Register path selector — patient self-serve (UI-SPEC 1.3)
  ///
  /// In en, this message translates to:
  /// **'Patient'**
  String get authPathPatient;

  /// Register path selector — staff with a registration code (UI-SPEC 1.3)
  ///
  /// In en, this message translates to:
  /// **'I have a staff code'**
  String get authPathStaffCode;

  /// Register path selector — no-code staff awaiting approval (UI-SPEC 1.3)
  ///
  /// In en, this message translates to:
  /// **'Request staff access'**
  String get authPathStaffRequest;

  /// Helper text under the registration-code field (UI-SPEC 1.3)
  ///
  /// In en, this message translates to:
  /// **'Issued by your facility admin.'**
  String get authStaffCodeHelperShort;

  /// Note shown on the no-code staff registration path (UI-SPEC 1.3)
  ///
  /// In en, this message translates to:
  /// **'An admin will review your request.'**
  String get authStaffRequestNote;

  /// Client-side format validation for the registration code (format only)
  ///
  /// In en, this message translates to:
  /// **'That doesn\'t look like a valid code.'**
  String get authCodeFormatInvalid;

  /// Combined error for any bad registration code — invalid/expired/used OR email-not-allowed OR role-mismatch (GoTrue masks the specific DB reason; D-25 refinement)
  ///
  /// In en, this message translates to:
  /// **'That code isn\'t valid for your email or selected role, or it\'s expired or already used.'**
  String get authCodeRejected;

  /// Role-first register dropdown label (UI-SPEC 1.3, D-25 refinement 2026-06-23)
  ///
  /// In en, this message translates to:
  /// **'I am a…'**
  String get authRoleSelectLabel;

  /// Placeholder shown in the role dropdown before a choice is made
  ///
  /// In en, this message translates to:
  /// **'Select your role'**
  String get authRoleSelectHint;

  /// Role dropdown option — a role not listed; requires a written explanation
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get authRoleOther;

  /// Validation when no role is selected on the register screen
  ///
  /// In en, this message translates to:
  /// **'Please select your role.'**
  String get authRoleSelectRequired;

  /// Shown after a staff role is selected on the role-first register screen (UI-SPEC 1.3)
  ///
  /// In en, this message translates to:
  /// **'Do you have a registration code?'**
  String get authHaveCodeQuestion;

  /// Register — staff has a registration code (reveals the code field)
  ///
  /// In en, this message translates to:
  /// **'Yes, I have a code'**
  String get authHaveCodeYes;

  /// Register — no code; the signup becomes a pending request an admin approves
  ///
  /// In en, this message translates to:
  /// **'No — request approval'**
  String get authHaveCodeNo;

  /// Label for the mandatory explanation field when 'Other' is the selected role
  ///
  /// In en, this message translates to:
  /// **'Describe your role'**
  String get authOtherRoleLabel;

  /// Helper under the 'Other' explanation field
  ///
  /// In en, this message translates to:
  /// **'Required — an admin reviews this to assign your role.'**
  String get authOtherRoleHelper;

  /// Validation when 'Other' is selected but no explanation is provided
  ///
  /// In en, this message translates to:
  /// **'Please describe your role so an admin can review it.'**
  String get authOtherRoleRequired;

  /// DF-29 — sign-up with an already-registered email (founder decision; intentionally departs from the D-45 enumeration-safe default for the sign-up path only)
  ///
  /// In en, this message translates to:
  /// **'This email is already registered.'**
  String get authEmailAlreadyRegistered;

  /// DF-29 — tappable action shown with the email-already-registered message → /login
  ///
  /// In en, this message translates to:
  /// **'Log in instead'**
  String get authLogInInstead;

  /// DF-29 — generic sign-up failure (any error that is neither email-exists nor a bad code)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create the account. Please try again later.'**
  String get authSignupFailedGeneric;

  /// Validation message when confirm-password differs (UI-SPEC 1.7)
  ///
  /// In en, this message translates to:
  /// **'Passwords don\'t match.'**
  String get authConfirmPasswordMismatch;

  /// Shown when the PDPB consent checkbox is unchecked at submit (D-35)
  ///
  /// In en, this message translates to:
  /// **'Please accept the privacy notice to continue.'**
  String get authConsentRequired;

  /// Verify-email screen title (UI-SPEC 1.4)
  ///
  /// In en, this message translates to:
  /// **'Check your email'**
  String get authCheckEmailTitle;

  /// Verify-email body with the masked destination email
  ///
  /// In en, this message translates to:
  /// **'We sent a 6-digit code to {email}. Enter it below to verify your account.'**
  String authCheckEmailBody(String email);

  /// Reset-password body (DF-35): enumeration-safe, with the masked destination email
  ///
  /// In en, this message translates to:
  /// **'If an account exists for {email}, we\'ve sent a 6-digit code. Enter it below with your new password.'**
  String authResetCodeSentBody(String email);

  /// Single accessible label for the 6-segment OTP field (UI-SPEC 1.4)
  ///
  /// In en, this message translates to:
  /// **'Verification code'**
  String get authVerificationCodeLabel;

  /// Error for a wrong/expired OTP (UI-SPEC 1.4)
  ///
  /// In en, this message translates to:
  /// **'That code is incorrect or has expired. Check your email or resend a new code.'**
  String get authOtpExpiredOrWrong;

  /// kDebugMode-only surface showing the test OTP (D-56c)
  ///
  /// In en, this message translates to:
  /// **'Dev OTP: {code}'**
  String authDevOtp(String code);

  /// Forgot-password screen title (UI-SPEC 1.6)
  ///
  /// In en, this message translates to:
  /// **'Reset your password'**
  String get authResetTitle;

  /// Forgot-password body copy (UI-SPEC 1.6). DF-35: a 6-digit code (verifyOTP type:recovery), not a link.
  ///
  /// In en, this message translates to:
  /// **'Enter your email and we\'ll send a 6-digit reset code.'**
  String get authResetBody;

  /// Forgot-password primary CTA (UI-SPEC 1.6). DF-35: sends a 6-digit code, not a link.
  ///
  /// In en, this message translates to:
  /// **'Send reset code'**
  String get authSendResetCode;

  /// Text-button returning to the sign-in screen
  ///
  /// In en, this message translates to:
  /// **'Back to sign in'**
  String get authBackToSignIn;

  /// Rate-limit feedback on forgot-password (D-45), shows duration only
  ///
  /// In en, this message translates to:
  /// **'Please wait {seconds}s before requesting another reset.'**
  String authResetRateLimited(int seconds);

  /// Reset-password screen title (UI-SPEC 1.7)
  ///
  /// In en, this message translates to:
  /// **'Set a new password'**
  String get authSetNewPasswordTitle;

  /// Label for the new-password field on the reset screen (UI-SPEC 1.7)
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get authNewPasswordLabel;

  /// Reset-password primary CTA (UI-SPEC 1.7)
  ///
  /// In en, this message translates to:
  /// **'Update password'**
  String get authUpdatePassword;

  /// Success message after a password reset (UI-SPEC 1.7)
  ///
  /// In en, this message translates to:
  /// **'Password updated. You can sign in now.'**
  String get authPasswordUpdated;

  /// Password strength label, score 0 (UI-SPEC 1.5)
  ///
  /// In en, this message translates to:
  /// **'Too weak'**
  String get authStrengthTooWeak;

  /// Password strength label, score 1 (UI-SPEC 1.5)
  ///
  /// In en, this message translates to:
  /// **'Weak'**
  String get authStrengthWeak;

  /// Password strength label, score 2 (UI-SPEC 1.5)
  ///
  /// In en, this message translates to:
  /// **'Fair'**
  String get authStrengthFair;

  /// Password strength label, score 3 (UI-SPEC 1.5)
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get authStrengthGood;

  /// Password strength label, score 4 (UI-SPEC 1.5)
  ///
  /// In en, this message translates to:
  /// **'Strong'**
  String get authStrengthStrong;

  /// Screen-reader announcement of the password strength (not color-only, UI-SPEC 1.5)
  ///
  /// In en, this message translates to:
  /// **'Password strength: {label}'**
  String authStrengthAnnounce(String label);

  /// Helper text under the password field (UI-SPEC 1.5)
  ///
  /// In en, this message translates to:
  /// **'Use 8+ characters. Longer is stronger.'**
  String get authStrengthHelper;

  /// Blocks submit when the password is below the strength threshold (UI-SPEC 1.5)
  ///
  /// In en, this message translates to:
  /// **'Choose a stronger password to continue.'**
  String get authStrengthTooWeakToSubmit;

  /// Heading above the live password-requirements checklist (DF-30)
  ///
  /// In en, this message translates to:
  /// **'Your password needs:'**
  String get authPwRequirementsTitle;

  /// Password requirement: minimum length (DF-30)
  ///
  /// In en, this message translates to:
  /// **'At least 8 characters'**
  String get authPwReqMinLength;

  /// Password requirement: at least one lowercase letter (DF-30)
  ///
  /// In en, this message translates to:
  /// **'A lowercase letter (a–z)'**
  String get authPwReqLower;

  /// Password requirement: at least one uppercase letter (DF-30)
  ///
  /// In en, this message translates to:
  /// **'An uppercase letter (A–Z)'**
  String get authPwReqUpper;

  /// Password requirement: at least one digit (DF-30)
  ///
  /// In en, this message translates to:
  /// **'A number (0–9)'**
  String get authPwReqDigit;

  /// Password requirement: at least one symbol (DF-30)
  ///
  /// In en, this message translates to:
  /// **'A symbol (e.g. ! @ # \$ %)'**
  String get authPwReqSpecial;

  /// Screen-reader status appended to a fulfilled password requirement (not color-only, DF-30)
  ///
  /// In en, this message translates to:
  /// **'met'**
  String get authPwReqMet;

  /// Screen-reader status appended to an unfulfilled password requirement (DF-30)
  ///
  /// In en, this message translates to:
  /// **'not met yet'**
  String get authPwReqUnmet;

  /// Submit-blocking validator message when the password fails one or more policy rules (DF-30)
  ///
  /// In en, this message translates to:
  /// **'Your password doesn\'t meet all the requirements yet.'**
  String get authPwReqNotMet;

  /// Awaiting-approval holding screen title (UI-SPEC 8.1)
  ///
  /// In en, this message translates to:
  /// **'Almost there'**
  String get authAwaitingApprovalTitle;

  /// Awaiting-approval body copy (UI-SPEC 8.1)
  ///
  /// In en, this message translates to:
  /// **'Your account is verified and waiting for an admin to approve your staff access. We\'ll let you know as soon as it\'s active.'**
  String get authAwaitingApprovalBodyDetail;

  /// Secondary line on the awaiting-approval screen (UI-SPEC 8.1)
  ///
  /// In en, this message translates to:
  /// **'Signed in as {email}'**
  String authSignedInAs(String email);

  /// Log-out action label (UI-SPEC 8.1 / 2.2)
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get authLogOut;

  /// Body of the log-out confirmation dialog (UI-SPEC 2.2)
  ///
  /// In en, this message translates to:
  /// **'Log out of Wumi Health? You\'ll need to sign in again.'**
  String get authLogOutConfirmBody;

  /// Generic Cancel action label used in dialogs
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// Re-auth / step-up prompt title (UI-SPEC 2.1)
  ///
  /// In en, this message translates to:
  /// **'Confirm it\'s you'**
  String get stepUpTitle;

  /// Step-up reason line shown before an admin permission change (UI-SPEC 2.1)
  ///
  /// In en, this message translates to:
  /// **'Verify your identity to change permissions.'**
  String get stepUpReasonOverride;

  /// Biometric CTA on the step-up prompt (UI-SPEC 2.1)
  ///
  /// In en, this message translates to:
  /// **'Use biometrics'**
  String get stepUpUseBiometrics;

  /// Password-fallback link on the step-up prompt (UI-SPEC 2.1)
  ///
  /// In en, this message translates to:
  /// **'Use password instead'**
  String get stepUpUsePassword;

  /// Confirm CTA after entering the password on the step-up prompt (UI-SPEC 2.1)
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get stepUpConfirm;

  /// Failure message on the step-up prompt (UI-SPEC 2.1)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t verify — try again or use your password.'**
  String get stepUpFailed;

  /// Cancel action on the step-up prompt
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get stepUpCancel;

  /// Step-up reason line shown before changing a sensitive security setting — biometric, lock-on-close, idle timeout, vault unlock method (DF-34)
  ///
  /// In en, this message translates to:
  /// **'Verify your identity to change security settings.'**
  String get securityStepUpReason;

  /// Admin users-list screen title (UI-SPEC 7.1)
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get adminUsersTitle;

  /// Search placeholder on the admin users-list (UI-SPEC 7.1)
  ///
  /// In en, this message translates to:
  /// **'Search by name or email'**
  String get adminUsersSearchHint;

  /// Role filter label on the admin users-list (UI-SPEC 7.1)
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get adminFilterRole;

  /// Status filter label on the admin users-list (UI-SPEC 7.1)
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get adminFilterStatus;

  /// The 'no filter' option for role/status dropdowns
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get adminFilterAll;

  /// Active status chip (UI-SPEC 7.1)
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get adminStatusActive;

  /// Pending status chip (UI-SPEC 7.1)
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get adminStatusPending;

  /// Empty state when no users match the filters (UI-SPEC 7.1)
  ///
  /// In en, this message translates to:
  /// **'No users match.'**
  String get adminUsersEmpty;

  /// Empty state for a facility admin with no staff (UI-SPEC 7.1)
  ///
  /// In en, this message translates to:
  /// **'No staff added to your facility yet.'**
  String get adminUsersEmptyFacility;

  /// Neutral permission-denied state — cosmetic reflection of the RLS denial (UI-SPEC 7.1)
  ///
  /// In en, this message translates to:
  /// **'You don\'t have access to user management.'**
  String get adminNoAccess;

  /// Generic error state with retry (P2)
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get adminGenericError;

  /// Retry button on error states (P2)
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get adminRetry;

  /// Admin user-detail screen title fallback (UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'Manage access'**
  String get adminManageAccess;

  /// Section header on the admin user-detail screen (UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get adminPermissionsSection;

  /// Override state — role default (UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'Inherited'**
  String get adminPermInherited;

  /// Override state — grant (UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'Granted'**
  String get adminPermGranted;

  /// Override state — deny (UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'Denied'**
  String get adminPermDenied;

  /// Save CTA on the admin user-detail screen (UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get adminSaveChanges;

  /// Helper for a read-only permission row (subset-of-own, D-47, UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'You can\'t change a permission you don\'t hold.'**
  String get adminPermDisabledHelper;

  /// Success SnackBar after saving an override (UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'Access updated. Changes apply immediately.'**
  String get adminAccessUpdated;

  /// Error when the RPC rejects an override (scope/subset violation, UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'You don\'t have authority to make that change.'**
  String get adminSaveRejected;

  /// Approve-staff action on a pending user (UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get adminApprove;

  /// Confirmation dialog when approving a pending staff member (UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'Approve this staff account?'**
  String get adminApproveConfirm;

  /// Success message after approving a staff member (UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'Staff account approved.'**
  String get adminApproved;

  /// Admin user-detail — the role a pending user asked for at signup (D-25 refinement)
  ///
  /// In en, this message translates to:
  /// **'Requested role'**
  String get adminRequestedRole;

  /// Admin user-detail — the 'Other' explanation a pending user provided
  ///
  /// In en, this message translates to:
  /// **'Their note'**
  String get adminRoleRequestReason;

  /// Admin user-detail — role dropdown shown when approving a pending user (D-25 refinement)
  ///
  /// In en, this message translates to:
  /// **'Assign role'**
  String get adminAssignRoleLabel;

  /// Admin user-detail — approve a pending staff member and assign the chosen role (D-34, D-25 refinement)
  ///
  /// In en, this message translates to:
  /// **'Approve & assign role'**
  String get adminApproveAssign;

  /// Confirmation dialog when approving + assigning a role
  ///
  /// In en, this message translates to:
  /// **'Approve this account as {role}?'**
  String adminApproveAssignConfirm(String role);

  /// Destructive confirmation before setting a deny override (UI-SPEC 7.2)
  ///
  /// In en, this message translates to:
  /// **'Deny {permission} for {user}? They\'ll lose this access immediately.'**
  String adminDenyConfirm(String permission, String user);

  /// Generic confirm button in admin dialogs
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get adminConfirm;

  /// Generic cancel button in admin dialogs
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get adminCancel;

  /// Read-only role/permission catalog title (UI-SPEC 7.3)
  ///
  /// In en, this message translates to:
  /// **'Roles & permissions'**
  String get adminPermCatalogTitle;

  /// Subtitle on the permission catalog (UI-SPEC 7.3)
  ///
  /// In en, this message translates to:
  /// **'What each role can do by default. Per-user changes are made on a user\'s profile.'**
  String get adminPermCatalogSubtitle;

  /// Note that the catalog is read-only in Phase 1 (UI-SPEC 7.3)
  ///
  /// In en, this message translates to:
  /// **'Read-only — custom roles arrive later.'**
  String get adminPermCatalogReadOnlyNote;

  /// Shown under a role with no seeded role_permissions
  ///
  /// In en, this message translates to:
  /// **'No default permissions.'**
  String get adminPermCatalogNoneForRole;

  /// Display label for the patient role
  ///
  /// In en, this message translates to:
  /// **'Patient'**
  String get roleLabPatient;

  /// Display label for the doctor role
  ///
  /// In en, this message translates to:
  /// **'Doctor'**
  String get roleLabDoctor;

  /// Display label for the nurse role
  ///
  /// In en, this message translates to:
  /// **'Nurse'**
  String get roleLabNurse;

  /// Display label for the lab_technician role
  ///
  /// In en, this message translates to:
  /// **'Lab Technician'**
  String get roleLabLabTechnician;

  /// Display label for the lab_admin role
  ///
  /// In en, this message translates to:
  /// **'Lab Admin'**
  String get roleLabLabAdmin;

  /// Display label for the pharmacist role
  ///
  /// In en, this message translates to:
  /// **'Pharmacist'**
  String get roleLabPharmacist;

  /// Display label for the clinic_admin role
  ///
  /// In en, this message translates to:
  /// **'Clinic Admin'**
  String get roleLabClinicAdmin;

  /// Display label for the hospital_admin role
  ///
  /// In en, this message translates to:
  /// **'Hospital Admin'**
  String get roleLabHospitalAdmin;

  /// Display label for the super_admin role
  ///
  /// In en, this message translates to:
  /// **'Super Admin'**
  String get roleLabSuperAdmin;

  /// Debug jump-menu entry for the login screen
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get debugScreenLogin;

  /// Debug jump-menu entry for the register screen
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get debugScreenRegister;

  /// Debug jump-menu entry for the verify-email screen
  ///
  /// In en, this message translates to:
  /// **'Verify email'**
  String get debugScreenVerifyEmail;

  /// Debug jump-menu entry for the forgot-password screen
  ///
  /// In en, this message translates to:
  /// **'Forgot password'**
  String get debugScreenForgotPassword;

  /// Debug jump-menu entry for the reset-password screen
  ///
  /// In en, this message translates to:
  /// **'Reset password'**
  String get debugScreenResetPassword;

  /// Debug jump-menu entry for the awaiting-approval screen
  ///
  /// In en, this message translates to:
  /// **'Awaiting approval'**
  String get debugScreenAwaitingApproval;

  /// Debug jump-menu entry for the admin users-list screen
  ///
  /// In en, this message translates to:
  /// **'Admin · Users list'**
  String get debugScreenAdminUsers;

  /// Debug jump-menu entry for the admin user-detail screen
  ///
  /// In en, this message translates to:
  /// **'Admin · User detail'**
  String get debugScreenAdminUserDetail;

  /// Debug jump-menu entry for the read-only permission catalog
  ///
  /// In en, this message translates to:
  /// **'Admin · Permission catalog'**
  String get debugScreenAdminPermCatalog;

  /// Section header for the auth/admin screen jump list in the debug menu
  ///
  /// In en, this message translates to:
  /// **'Auth & admin screens'**
  String get debugScreensSection;

  /// Role-home identity-header greeting (UI-SPEC 6.1)
  ///
  /// In en, this message translates to:
  /// **'Hello, {firstName}'**
  String shellGreeting(String firstName);

  /// Brief SnackBar shown when a non-functional placeholder quick-action / tab is tapped (ENGINEERING.md §2.1 — honest, not a fake screen)
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get shellComingSoon;

  /// Small pill on a quick-action card marking it as a not-yet-built placeholder
  ///
  /// In en, this message translates to:
  /// **'Soon'**
  String get shellSoonPill;

  /// Section header above the role-home quick-actions grid
  ///
  /// In en, this message translates to:
  /// **'Quick actions'**
  String get shellQuickActions;

  /// Bottom-nav destination label — Home (all role shells)
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// Bottom-nav destination label — Health (patient shell, health-card tab)
  ///
  /// In en, this message translates to:
  /// **'Health'**
  String get navHealth;

  /// Bottom-nav destination label — Records (patient shell)
  ///
  /// In en, this message translates to:
  /// **'Records'**
  String get navRecords;

  /// Bottom-nav destination label — Profile (patient/doctor/nurse/lab/pharmacist shells)
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get navProfile;

  /// Bottom-nav destination label — Patients (doctor shell)
  ///
  /// In en, this message translates to:
  /// **'Patients'**
  String get navPatients;

  /// Bottom-nav destination label — Tasks (nurse shell)
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get navTasks;

  /// Bottom-nav destination label — Results (lab shell)
  ///
  /// In en, this message translates to:
  /// **'Results'**
  String get navResults;

  /// Bottom-nav destination label — Prescriptions (pharmacist shell)
  ///
  /// In en, this message translates to:
  /// **'Prescriptions'**
  String get navPrescriptions;

  /// Bottom-nav destination label — Authz (admin shell; shown only when the live staff.manage permission check passes)
  ///
  /// In en, this message translates to:
  /// **'Authz'**
  String get navAuthz;

  /// Bottom-nav destination label — Settings (admin/super-admin shells)
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// Bottom-nav destination label — Users (super-admin shell)
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get navUsers;

  /// Bottom-nav destination label — Audit (super-admin shell)
  ///
  /// In en, this message translates to:
  /// **'Audit'**
  String get navAudit;

  /// Patient home stat tile — number of visits (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Visits'**
  String get patientStatVisits;

  /// Patient home stat tile — number of reports (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get patientStatReports;

  /// Patient home stat tile — number of medications (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Meds'**
  String get patientStatMeds;

  /// Title of the patient home timeline placeholder card
  ///
  /// In en, this message translates to:
  /// **'Your timeline'**
  String get patientTimelineTitle;

  /// Helper line under the patient home timeline placeholder
  ///
  /// In en, this message translates to:
  /// **'Starts at your first visit.'**
  String get patientTimelineHelper;

  /// Patient quick-action card label — find care (placeholder)
  ///
  /// In en, this message translates to:
  /// **'Find care'**
  String get patientActionFindCare;

  /// Patient quick-action card label — my reports (placeholder)
  ///
  /// In en, this message translates to:
  /// **'My reports'**
  String get patientActionReports;

  /// Patient Home quick-action card label. Wired in plan 07-11 (D7-29) — it deep-links into the booking flow, so the label names the CREATE action rather than the list (the list is the Appointments tab). No longer a placeholder
  ///
  /// In en, this message translates to:
  /// **'Book appointment'**
  String get patientActionAppointments;

  /// Patient quick-action card label — medications (placeholder)
  ///
  /// In en, this message translates to:
  /// **'Medications'**
  String get patientActionMedications;

  /// Patient Home quick-action — open the Records tab (wired)
  ///
  /// In en, this message translates to:
  /// **'View records'**
  String get patientActionViewRecords;

  /// Patient Home quick-action — open the QR health card (wired)
  ///
  /// In en, this message translates to:
  /// **'Health card'**
  String get patientActionHealthCard;

  /// Heading for the Home recent-activity slice (UI-SPEC §1)
  ///
  /// In en, this message translates to:
  /// **'Recent activity'**
  String get homeRecentActivityHeading;

  /// Home recent-activity — link to the full Records timeline
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get homeRecentActivitySeeAll;

  /// Home recent-activity slice — calm inline load-error copy
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your recent activity.'**
  String get homeRecentActivityError;

  /// Home recent-activity slice — fresh-account mini-empty body
  ///
  /// In en, this message translates to:
  /// **'When you visit a clinic, get a test, or add a note, it appears here.'**
  String get homeRecentActivityEmptyBody;

  /// App-bar / header title for the patient health-card placeholder (UI-SPEC 6.2)
  ///
  /// In en, this message translates to:
  /// **'Health card'**
  String get healthCardTitle;

  /// Primary placeholder line on the health-card screen (Phase 1 — no QR/CNIC yet)
  ///
  /// In en, this message translates to:
  /// **'Your health card is being prepared'**
  String get healthCardComingSoon;

  /// Secondary placeholder note on the health-card screen explaining Phase 2 scope
  ///
  /// In en, this message translates to:
  /// **'Full QR health card and CNIC linking will be available in a future update.'**
  String get healthCardPhaseTwoNote;

  /// RETIRED (Phase 1 only) — Placeholder App-ID slot; the real health card (Plan 06) renders the actual app_id via healthCardAppIdLabel instead. Key kept for l10n history; no longer rendered anywhere.
  ///
  /// In en, this message translates to:
  /// **'App ID ····'**
  String get healthCardAppIdPlaceholder;

  /// UI-SPEC §A2 real App ID caption on the digital health card
  ///
  /// In en, this message translates to:
  /// **'App ID'**
  String get healthCardAppIdLabel;

  /// UI-SPEC §A2 boarding-pass 'Available offline' pill
  ///
  /// In en, this message translates to:
  /// **'Available offline'**
  String get healthCardOfflinePill;

  /// UI-SPEC §A2 privacy-reassurance line
  ///
  /// In en, this message translates to:
  /// **'Your card holds only a secure code — never your medical data.'**
  String get healthCardPrivacyLine;

  /// UI-SPEC §A2 regenerate-card action label
  ///
  /// In en, this message translates to:
  /// **'Regenerate card'**
  String get healthCardRegenerateCta;

  /// UI-SPEC §A2 regenerate destructive-confirm dialog title
  ///
  /// In en, this message translates to:
  /// **'Regenerate your card?'**
  String get healthCardRegenerateConfirmTitle;

  /// UI-SPEC §A2 regenerate destructive-confirm dialog body
  ///
  /// In en, this message translates to:
  /// **'Your current QR code will stop working — reprint or reshare it after.'**
  String get healthCardRegenerateConfirmBody;

  /// UI-SPEC §A2 regenerate success confirmation
  ///
  /// In en, this message translates to:
  /// **'New card ready. Your old QR code no longer works.'**
  String get healthCardRegenerateSuccess;

  /// UI-SPEC §A2 regenerate generic error
  ///
  /// In en, this message translates to:
  /// **'Something went wrong regenerating your card. Please try again.'**
  String get healthCardRegenerateError;

  /// UI-SPEC §A2 empty-state heading (no identity set yet)
  ///
  /// In en, this message translates to:
  /// **'Your health card is almost ready'**
  String get healthCardEmptyTitle;

  /// UI-SPEC §A2 empty-state body
  ///
  /// In en, this message translates to:
  /// **'Add your ID and details to activate your card.'**
  String get healthCardEmptyBody;

  /// UI-SPEC §A2 empty-state CTA — routes to the A1 identity-capture screen
  ///
  /// In en, this message translates to:
  /// **'Finish setting up your record'**
  String get healthCardEmptyCta;

  /// UI-SPEC §A2 accessible label for the card QR
  ///
  /// In en, this message translates to:
  /// **'QR code for your health card. Scan to look up your record.'**
  String get healthCardQrSemanticsLabel;

  /// Shared cancel label for the regenerate-confirm dialog
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get healthCardCancel;

  /// Patient records placeholder — empty-state heading
  ///
  /// In en, this message translates to:
  /// **'No records yet'**
  String get recordsEmptyTitle;

  /// Patient records placeholder — empty-state body
  ///
  /// In en, this message translates to:
  /// **'Your records will appear here as you visit providers.'**
  String get recordsEmptyBody;

  /// Title for the minimal role profile placeholder screen (UI-SPEC 5.2)
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profileTitle;

  /// Profile link row — Security settings
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get profileLinkSecurity;

  /// Profile link row — Appearance (theme switch; user-facing picker is a later phase)
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get profileLinkAppearance;

  /// Profile hub link row — patient-reported medical info (UI-SPEC §5)
  ///
  /// In en, this message translates to:
  /// **'Medical info'**
  String get profileHubMedicalInfo;

  /// Profile hub link row — the tiered profile-edit form (UI-SPEC §5→§7)
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get profileHubEditProfile;

  /// Profile hub link row — consent / who can see my record (UI-SPEC §5)
  ///
  /// In en, this message translates to:
  /// **'Manage access'**
  String get profileHubManageAccess;

  /// Profile hub link row — who accessed / changed my record (UI-SPEC §5)
  ///
  /// In en, this message translates to:
  /// **'Access history'**
  String get profileHubAccessHistory;

  /// Profile hub link row — the step-up-gated sensitive-records vault (UI-SPEC §5)
  ///
  /// In en, this message translates to:
  /// **'Vault'**
  String get profileHubVault;

  /// Trailing lock affordance on the Vault row — 'Vault · protected' (UI-SPEC §5)
  ///
  /// In en, this message translates to:
  /// **'Protected'**
  String get profileHubVaultProtected;

  /// Profile hub link row — Settings (Appearance + Security; UI-SPEC §5)
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get profileHubSettings;

  /// Profile edit screen title (UI-SPEC §7)
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get profileEditTitle;

  /// Profile edit load-error copy
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your profile. Check your connection and tap Retry.'**
  String get profileEditLoadError;

  /// Retry button on the profile-edit error state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get profileEditRetry;

  /// Success toast after a profile field saves
  ///
  /// In en, this message translates to:
  /// **'Saved.'**
  String get profileEditSaved;

  /// Offline-queued edit confirmation (UI-SPEC copywriting)
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — your change is saved and will sync when you\'re back online.'**
  String get profileEditQueuedOffline;

  /// Generic save error for a profile edit
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your change. Check your connection and try again.'**
  String get profileEditSaveError;

  /// Section header for the free-edit emergency-contact tier
  ///
  /// In en, this message translates to:
  /// **'Emergency contact'**
  String get profileEditEmergencyContact;

  /// Helper under the emergency-contact section
  ///
  /// In en, this message translates to:
  /// **'Who should we contact in an emergency? You can change this anytime.'**
  String get profileEditEmergencyContactHelp;

  /// Emergency-contact name field label
  ///
  /// In en, this message translates to:
  /// **'Contact name'**
  String get profileEditEcNameLabel;

  /// Emergency-contact phone field label
  ///
  /// In en, this message translates to:
  /// **'Contact phone'**
  String get profileEditEcPhoneLabel;

  /// Validation when a phone is given without a name
  ///
  /// In en, this message translates to:
  /// **'Add a name for this contact, or clear the phone number.'**
  String get profileEditEcNameRequired;

  /// Primary CTA to save the emergency contact (UI-SPEC §7)
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get profileEditSaveChanges;

  /// Section header for the OTP-verified email/phone tier
  ///
  /// In en, this message translates to:
  /// **'Contact methods'**
  String get profileEditContactMethods;

  /// Email row label on the edit form
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get profileEditEmailLabel;

  /// Phone row label on the edit form
  ///
  /// In en, this message translates to:
  /// **'Account phone'**
  String get profileEditPhoneLabel;

  /// No description provided for @profileEditBothInboxes.
  ///
  /// In en, this message translates to:
  /// **'Check both your current and new inboxes. Follow the confirmation links if provided, then check the email change here.'**
  String get profileEditBothInboxes;

  /// No description provided for @profileEditCheckEmail.
  ///
  /// In en, this message translates to:
  /// **'Check email change'**
  String get profileEditCheckEmail;

  /// Shown for a field the patient has not provided yet
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get profileEditNotSet;

  /// Affordance to open the email/phone change sheet
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get profileEditChange;

  /// Section header for the read-only document-verified-deferred tier
  ///
  /// In en, this message translates to:
  /// **'Verified details'**
  String get profileEditVerifiedDetails;

  /// Read-only name row label
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get profileEditNameLabel;

  /// Read-only date-of-birth row label
  ///
  /// In en, this message translates to:
  /// **'Date of birth'**
  String get profileEditDobLabel;

  /// Read-only gender row label
  ///
  /// In en, this message translates to:
  /// **'Gender'**
  String get profileEditGenderLabel;

  /// Read-only address row label
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get profileEditAddressLabel;

  /// Read-only blood-group row label
  ///
  /// In en, this message translates to:
  /// **'Blood group'**
  String get profileEditBloodGroupLabel;

  /// The verbatim honest deferred-verification line (DF-47/Phase-8) on each read-only row
  ///
  /// In en, this message translates to:
  /// **'Changing this needs document verification — coming in a later update.'**
  String get profileEditDeferredVerification;

  /// Section header for the never-editable CNIC tier
  ///
  /// In en, this message translates to:
  /// **'Identity document'**
  String get profileEditIdentityDocument;

  /// CNIC row label (read-only)
  ///
  /// In en, this message translates to:
  /// **'CNIC'**
  String get profileEditCnicLabel;

  /// Call/request note under the read-only CNIC row
  ///
  /// In en, this message translates to:
  /// **'Your CNIC can\'t be changed here. If it\'s wrong, contact support to request a correction.'**
  String get profileEditCnicNote;

  /// Email-change sheet title
  ///
  /// In en, this message translates to:
  /// **'Change your email'**
  String get profileEditChangeEmailTitle;

  /// Phone-change sheet title
  ///
  /// In en, this message translates to:
  /// **'Change your phone'**
  String get profileEditChangePhoneTitle;

  /// Shows the current email/phone as context in the change sheet
  ///
  /// In en, this message translates to:
  /// **'Current: {value}'**
  String profileEditChangeCurrent(String value);

  /// New-email field label in the change sheet
  ///
  /// In en, this message translates to:
  /// **'New email'**
  String get profileEditNewEmailLabel;

  /// New-phone field label in the change sheet
  ///
  /// In en, this message translates to:
  /// **'New phone'**
  String get profileEditNewPhoneLabel;

  /// Validation when the new email is empty
  ///
  /// In en, this message translates to:
  /// **'Enter your new email address.'**
  String get profileEditEmailRequired;

  /// Validation when the new email is malformed
  ///
  /// In en, this message translates to:
  /// **'That doesn\'t look like a valid email address.'**
  String get profileEditEmailInvalid;

  /// Validation when the phone is not a valid PK mobile
  ///
  /// In en, this message translates to:
  /// **'Enter a valid Pakistani mobile number (03XX-XXXXXXX).'**
  String get profileEditPhoneInvalid;

  /// CTA to trigger the GoTrue verification code
  ///
  /// In en, this message translates to:
  /// **'Send code'**
  String get profileEditSendCode;

  /// Instruction above the OTP field in the change sheet
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit code we sent to {target}.'**
  String profileEditEnterCode(String target);

  /// Accessible label for the OTP code field
  ///
  /// In en, this message translates to:
  /// **'Verification code'**
  String get profileEditCodeFieldLabel;

  /// CTA to verify the entered OTP code
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get profileEditVerify;

  /// The specific OTP-mismatch error copy (UI-SPEC §7 Copywriting Contract)
  ///
  /// In en, this message translates to:
  /// **'That code didn\'t match. Check the code we sent to {target} and try again.'**
  String profileEditOtpMismatch(String target);

  /// Error when the updateUser send-code step fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send the code. Check your connection and try again.'**
  String get profileEditChangeSendError;

  /// Success confirmation after an email change is verified
  ///
  /// In en, this message translates to:
  /// **'Email updated.'**
  String get profileEditEmailChanged;

  /// Success confirmation after a phone change is verified
  ///
  /// In en, this message translates to:
  /// **'Phone updated.'**
  String get profileEditPhoneChanged;

  /// Honest production gate for phone change (no SMS gateway, DF-13)
  ///
  /// In en, this message translates to:
  /// **'Changing your phone by SMS isn\'t available yet — it\'s coming in a later update.'**
  String get profileEditPhoneComingSoon;

  /// Generic Done button label
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

  /// Doctor home stat tile — today's encounters (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get doctorStatToday;

  /// Doctor home stat tile — pending items (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get doctorStatPending;

  /// Doctor home primary placeholder card title
  ///
  /// In en, this message translates to:
  /// **'Today\'s schedule'**
  String get doctorPrimaryCardTitle;

  /// Doctor home primary placeholder card helper
  ///
  /// In en, this message translates to:
  /// **'Encounters appear here once scheduling is live.'**
  String get doctorPrimaryCardHelper;

  /// Doctor quick-action — find patient (placeholder)
  ///
  /// In en, this message translates to:
  /// **'Find patient'**
  String get doctorActionFindPatient;

  /// Doctor quick-action — encounters (placeholder)
  ///
  /// In en, this message translates to:
  /// **'Encounters'**
  String get doctorActionEncounters;

  /// Nurse home stat tile — open tasks (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get nurseStatTasks;

  /// Nurse home stat tile — due items (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Due'**
  String get nurseStatDue;

  /// Nurse home primary placeholder card title
  ///
  /// In en, this message translates to:
  /// **'Care tasks'**
  String get nursePrimaryCardTitle;

  /// Nurse home primary placeholder card helper
  ///
  /// In en, this message translates to:
  /// **'Assigned tasks appear here once wards are set up.'**
  String get nursePrimaryCardHelper;

  /// Nurse quick-action — record vitals (placeholder)
  ///
  /// In en, this message translates to:
  /// **'Record vitals'**
  String get nurseActionVitals;

  /// Nurse quick-action — my tasks (placeholder)
  ///
  /// In en, this message translates to:
  /// **'My tasks'**
  String get nurseActionTasks;

  /// Lab home stat tile — pending orders (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get labStatPending;

  /// Lab home stat tile — ready results (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get labStatReady;

  /// Lab home primary placeholder card title
  ///
  /// In en, this message translates to:
  /// **'Test orders'**
  String get labPrimaryCardTitle;

  /// Lab home primary placeholder card helper
  ///
  /// In en, this message translates to:
  /// **'Incoming orders appear here once labs are connected.'**
  String get labPrimaryCardHelper;

  /// Lab quick-action — publish results (placeholder)
  ///
  /// In en, this message translates to:
  /// **'Publish results'**
  String get labActionResults;

  /// Lab quick-action — orders (placeholder)
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get labActionOrders;

  /// Lab inbox — Available lane header + stat tile (unclaimed orders)
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get labInboxLaneAvailable;

  /// Lab inbox — In-progress lane header + stat tile (accepted by this lab)
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get labInboxLaneInProgress;

  /// Lab inbox — On-hold lane header + stat tile (awaiting re-collection)
  ///
  /// In en, this message translates to:
  /// **'On hold'**
  String get labInboxLaneOnHold;

  /// Lab inbox — pinned triage strip header; count = urgent and STAT orders waiting
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Needs attention} =1{Needs attention · 1 order} other{Needs attention · {count} orders}}'**
  String labInboxNeedsAttention(int count);

  /// Lab inbox — the buffered realtime 'N new orders' pill (D5-30)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new order} other{{count} new orders}}'**
  String labInboxNewOrders(int count);

  /// Lab inbox — inline claim button on an Available row
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get labInboxAccept;

  /// Lab inbox — snackbar after a winning claim
  ///
  /// In en, this message translates to:
  /// **'Order accepted — details unlocked below.'**
  String get labInboxAcceptSuccess;

  /// Lab inbox — snackbar when the claim loses (the row is removed)
  ///
  /// In en, this message translates to:
  /// **'Another lab just accepted this order.'**
  String get labInboxAcceptLost;

  /// Lab inbox — snackbar when the claim RPC fails (transport/permission)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t accept this order. Check your connection and try again.'**
  String get labInboxAcceptError;

  /// Lab inbox — quiet inline affordance on a realtime socket drop (keeps last-good queue)
  ///
  /// In en, this message translates to:
  /// **'Reconnecting…'**
  String get labInboxReconnecting;

  /// Lab inbox — empty-state heading
  ///
  /// In en, this message translates to:
  /// **'No incoming orders'**
  String get labInboxEmptyTitle;

  /// Lab inbox — empty-state body
  ///
  /// In en, this message translates to:
  /// **'New lab orders appear here the moment a clinician places one.'**
  String get labInboxEmptyBody;

  /// Lab inbox — error-state heading
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh the queue'**
  String get labInboxErrorTitle;

  /// Lab inbox — error-state body
  ///
  /// In en, this message translates to:
  /// **'Showing the last-loaded orders. Check your connection and tap Retry.'**
  String get labInboxErrorBody;

  /// Lab inbox — error-state retry button
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get labInboxRetry;

  /// Lab inbox — load failure message (passed to the RPC for a localized retry)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh the queue. Showing the last-loaded orders.'**
  String get labInboxLoadError;

  /// Lab inbox — dense row metadata (App-ID + placed time, NO patient name, D5-31)
  ///
  /// In en, this message translates to:
  /// **'{appId} · Placed {time}'**
  String labInboxRowMeta(String appId, String time);

  /// Lab inbox — semantic label for the cosmetic header notification bell (P10 owns the center)
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get labInboxNotificationsLabel;

  /// Lab order detail — app-bar title (Composition ②)
  ///
  /// In en, this message translates to:
  /// **'Order'**
  String get labOrderDetailTitle;

  /// Lab order detail — audited-open failure (error state + Retry)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this order. Check your connection and tap Retry.'**
  String get labOrderOpenError;

  /// Lab order detail — reject / put-on-hold RPC failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t complete that action. Check your connection and try again.'**
  String get labOrderActionError;

  /// Lab order detail — pre-claim caption (the reason + demographics stay hidden until accept, D5-31)
  ///
  /// In en, this message translates to:
  /// **'Details unlock after you accept.'**
  String get labOrderPreClaimHint;

  /// Lab order detail — the big pre-claim Accept CTA (fires the atomic claim)
  ///
  /// In en, this message translates to:
  /// **'Accept order'**
  String get labOrderAcceptCta;

  /// Lab order detail — post-claim status chip (the order is held by this lab)
  ///
  /// In en, this message translates to:
  /// **'Accepted by you'**
  String get labOrderAcceptedChip;

  /// Lab order detail — label above the decrypted clinical reason (🔓, D5-32)
  ///
  /// In en, this message translates to:
  /// **'Clinical reason'**
  String get labOrderReasonLabel;

  /// Lab order detail — shown post-claim when the ordering clinician gave no reason (honest, not blank)
  ///
  /// In en, this message translates to:
  /// **'No clinical reason was provided.'**
  String get labOrderReasonEmpty;

  /// Lab order detail — the patient's age in the age/sex hero line (D5-33)
  ///
  /// In en, this message translates to:
  /// **'{age} yrs'**
  String labOrderAgeYears(int age);

  /// Lab order detail — meta-row label for the patient App-ID (D5-31)
  ///
  /// In en, this message translates to:
  /// **'App-ID'**
  String get labOrderMetaAppId;

  /// Lab order detail — meta-row label for the order's placed date/time
  ///
  /// In en, this message translates to:
  /// **'Placed'**
  String get labOrderMetaPlaced;

  /// Lab order detail — post-claim primary CTA (→ the result-entry grid, 05-09)
  ///
  /// In en, this message translates to:
  /// **'Enter results'**
  String get labOrderEnterResults;

  /// Lab order detail — secondary action opening the put-on-hold sheet
  ///
  /// In en, this message translates to:
  /// **'Put on hold'**
  String get labOrderHoldCta;

  /// Lab order detail — secondary action opening the reject sheet (ellipsis: a sheet follows)
  ///
  /// In en, this message translates to:
  /// **'Reject…'**
  String get labOrderRejectCta;

  /// Lab order detail — reject sheet title (destructive)
  ///
  /// In en, this message translates to:
  /// **'Reject this order?'**
  String get labOrderRejectTitle;

  /// Lab order detail — reject sheet body
  ///
  /// In en, this message translates to:
  /// **'Give a reason (e.g. hemolyzed sample, duplicate, wrong test). The ordering provider is notified and the order is closed.'**
  String get labOrderRejectBody;

  /// Lab order detail — reject-reason field hint
  ///
  /// In en, this message translates to:
  /// **'Reason for rejecting'**
  String get labOrderRejectHint;

  /// Lab order detail — reject-reason field helper (the RPC requires ≥ 10 chars)
  ///
  /// In en, this message translates to:
  /// **'At least 10 characters.'**
  String get labOrderRejectMinHint;

  /// Lab order detail — reject sheet destructive confirm button
  ///
  /// In en, this message translates to:
  /// **'Reject order'**
  String get labOrderRejectConfirm;

  /// Lab order detail — reject sheet safe-default dismiss button
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get labOrderRejectCancel;

  /// Lab order detail — snackbar after a successful reject
  ///
  /// In en, this message translates to:
  /// **'Order rejected — the ordering provider was notified.'**
  String get labOrderRejectedToast;

  /// Lab order detail — put-on-hold sheet title
  ///
  /// In en, this message translates to:
  /// **'Put this order on hold?'**
  String get labOrderHoldTitle;

  /// Lab order detail — put-on-hold sheet body
  ///
  /// In en, this message translates to:
  /// **'Use this when you\'re waiting on a re-collection. It stays yours; the ordering provider is notified.'**
  String get labOrderHoldBody;

  /// Lab order detail — put-on-hold sheet confirm button
  ///
  /// In en, this message translates to:
  /// **'Put on hold'**
  String get labOrderHoldConfirm;

  /// Lab order detail — put-on-hold sheet safe-default dismiss button
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get labOrderHoldCancel;

  /// Lab order detail — snackbar after a successful put-on-hold
  ///
  /// In en, this message translates to:
  /// **'Order on hold — the ordering provider was notified.'**
  String get labOrderHeldToast;

  /// Lab result-entry — app-bar title (placeholder route this plan owns; real grid in 05-09)
  ///
  /// In en, this message translates to:
  /// **'Enter results'**
  String get labResultEntryTitle;

  /// Lab result-entry — app-bar chip marking an unpublished draft report
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get labResultDraftChip;

  /// Lab result-entry — quiet inline note under the app-bar (autosaved draft)
  ///
  /// In en, this message translates to:
  /// **'Draft saved.'**
  String get labResultDraftSavedNote;

  /// Lab result-entry — the analyte-grid section header
  ///
  /// In en, this message translates to:
  /// **'Results · {count} analytes · auto-flagged'**
  String labResultResultsSection(int count);

  /// Lab result-entry — the running entered-value count under the Results header
  ///
  /// In en, this message translates to:
  /// **'{valued} of {total} values entered'**
  String labResultValueCount(int valued, int total);

  /// Lab result-entry — the analyte value input hint
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get labResultValueHint;

  /// Lab result-entry — per-field validation when a numeric value is not a number
  ///
  /// In en, this message translates to:
  /// **'Enter a number.'**
  String get labResultInvalidNumber;

  /// Lab result-entry — action opening the LOINC picker to add an analyte (D5-06)
  ///
  /// In en, this message translates to:
  /// **'Add analyte'**
  String get labResultAddAnalyte;

  /// Lab result-entry — the add-analyte search field hint
  ///
  /// In en, this message translates to:
  /// **'Search LOINC analytes'**
  String get labResultAddAnalyteHint;

  /// Lab result-entry — the add-analyte search failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t search analytes. Try again.'**
  String get labResultAddAnalyteError;

  /// Lab result-entry — remove an analyte row from the grid (expanded action)
  ///
  /// In en, this message translates to:
  /// **'Remove analyte'**
  String get labResultRemoveAnalyte;

  /// Lab result-entry — the value-type selector label (D5-07)
  ///
  /// In en, this message translates to:
  /// **'Value type'**
  String get labResultTypeLabel;

  /// Lab result-entry — value type: numeric (quantity)
  ///
  /// In en, this message translates to:
  /// **'Numeric'**
  String get labResultTypeNumeric;

  /// Lab result-entry — value type: coded (dropdown from analyte_value_sets)
  ///
  /// In en, this message translates to:
  /// **'Coded'**
  String get labResultTypeCoded;

  /// Lab result-entry — value type: free text
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get labResultTypeText;

  /// Lab result-entry — value type: boolean
  ///
  /// In en, this message translates to:
  /// **'Yes / No'**
  String get labResultTypeBoolean;

  /// Lab result-entry — value type: integer
  ///
  /// In en, this message translates to:
  /// **'Integer'**
  String get labResultTypeInteger;

  /// Lab result-entry — boolean value: true (positive)
  ///
  /// In en, this message translates to:
  /// **'Positive'**
  String get labResultBoolTrue;

  /// Lab result-entry — boolean value: false (negative)
  ///
  /// In en, this message translates to:
  /// **'Negative'**
  String get labResultBoolFalse;

  /// Lab result-entry — coded dropdown hint
  ///
  /// In en, this message translates to:
  /// **'Select a result'**
  String get labResultCodedHint;

  /// Lab result-entry — shown when a codeable analyte has no seeded value set
  ///
  /// In en, this message translates to:
  /// **'No coded answers for this analyte.'**
  String get labResultCodedNone;

  /// Lab result-entry — the confirmed unit field label (D5-11)
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get labResultUnitLabel;

  /// Lab result-entry — reference range lower-bound field label
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get labResultRangeLow;

  /// Lab result-entry — reference range upper-bound field label
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get labResultRangeHigh;

  /// Lab result-entry — the collapsed-row reference range label
  ///
  /// In en, this message translates to:
  /// **'Ref: {range}'**
  String labResultRangeLabel(String range);

  /// Lab result-entry — the reference-range prefill note (D5-08)
  ///
  /// In en, this message translates to:
  /// **'Range prefilled from the catalog — confirm or edit it.'**
  String get labResultRangeHint;

  /// Lab result-entry — the interpretation override picker label (D5-09)
  ///
  /// In en, this message translates to:
  /// **'Interpretation'**
  String get labResultOverrideLabel;

  /// Lab result-entry — the interpretation override option that clears a manual override (recompute)
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get labResultOverrideAuto;

  /// Lab result-entry — the per-analyte note field label (C12)
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get labResultNoteLabel;

  /// Lab result-entry — the per-analyte note field hint
  ///
  /// In en, this message translates to:
  /// **'Optional analyte note'**
  String get labResultNoteHint;

  /// Lab result-entry — auto-flag chip: normal (labNormal)
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get labResultFlagNormal;

  /// Lab result-entry — auto-flag chip: below range (labAbnormal)
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get labResultFlagLow;

  /// Lab result-entry — auto-flag chip: above range (labAbnormal)
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get labResultFlagHigh;

  /// Lab result-entry — auto-flag chip: abnormal, non-critical (labAbnormal)
  ///
  /// In en, this message translates to:
  /// **'Abnormal'**
  String get labResultFlagAbnormal;

  /// Lab result-entry — auto-flag chip: critical, LL/HH or overridden-A (labCritical, C11)
  ///
  /// In en, this message translates to:
  /// **'Critical'**
  String get labResultFlagCritical;

  /// Lab result-entry — auto-flag chip: not yet interpreted (pending)
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get labResultFlagPending;

  /// Lab result-entry — the specimen section header (D5-12)
  ///
  /// In en, this message translates to:
  /// **'Specimen'**
  String get labResultSpecimenSection;

  /// Lab result-entry — specimen type field label
  ///
  /// In en, this message translates to:
  /// **'Specimen type'**
  String get labResultSpecimenType;

  /// Lab result-entry — specimen type field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. blood, urine, serum'**
  String get labResultSpecimenTypeHint;

  /// Lab result-entry — specimen note field label (encrypted server-side)
  ///
  /// In en, this message translates to:
  /// **'Specimen note (optional)'**
  String get labResultSpecimenNote;

  /// Lab result-entry — specimen note field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. hemolyzed; non-fasting'**
  String get labResultSpecimenNoteHint;

  /// Lab result-entry — action to pick the specimen collection date/time
  ///
  /// In en, this message translates to:
  /// **'Set date & time'**
  String get labResultPickDate;

  /// Lab result-entry — shown when no specimen collection time is set
  ///
  /// In en, this message translates to:
  /// **'Collection time not set'**
  String get labResultNotCollected;

  /// Lab result-entry — the attach-report section header (D5-21)
  ///
  /// In en, this message translates to:
  /// **'Attach report (PDF or image)'**
  String get labResultAttachSection;

  /// Lab result-entry — pick a PDF report to attach
  ///
  /// In en, this message translates to:
  /// **'Add PDF'**
  String get labResultAttachPdf;

  /// Lab result-entry — pick an image plate to attach
  ///
  /// In en, this message translates to:
  /// **'Add image'**
  String get labResultAttachImage;

  /// Lab result-entry — empty state for the attachment list
  ///
  /// In en, this message translates to:
  /// **'No files attached yet.'**
  String get labResultAttachEmpty;

  /// Lab result-entry — the per-attachment remove button tooltip
  ///
  /// In en, this message translates to:
  /// **'Remove file'**
  String get labResultRemoveFile;

  /// Lab result-entry — attach failure: file too large
  ///
  /// In en, this message translates to:
  /// **'That file is over the 10 MB limit.'**
  String get labResultAttachTooLarge;

  /// Lab result-entry — attach failure: unsupported extension
  ///
  /// In en, this message translates to:
  /// **'Only PDF or image files can be attached.'**
  String get labResultAttachBadType;

  /// Lab result-entry — generic attach failure
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t attach the file. Try again.'**
  String get labResultAttachError;

  /// Lab result-entry — remove-attachment confirm sheet title (entered-in-error, D5-23)
  ///
  /// In en, this message translates to:
  /// **'Remove this file?'**
  String get labResultRemoveTitle;

  /// Lab result-entry — remove-attachment confirm sheet body
  ///
  /// In en, this message translates to:
  /// **'{file} will be marked entered-in-error and hidden from the report — the record keeps an audit trail; this can\'t be undone.'**
  String labResultRemoveBody(String file);

  /// Lab result-entry — remove-attachment destructive confirm
  ///
  /// In en, this message translates to:
  /// **'Remove file'**
  String get labResultRemoveConfirm;

  /// Lab result-entry — remove-attachment safe-default dismiss
  ///
  /// In en, this message translates to:
  /// **'Keep file'**
  String get labResultRemoveCancel;

  /// Lab result-entry — snackbar after a soft-removed attachment
  ///
  /// In en, this message translates to:
  /// **'File removed.'**
  String get labResultRemovedToast;

  /// Lab result-entry — the sticky primary CTA (re-auth then publish)
  ///
  /// In en, this message translates to:
  /// **'Publish results'**
  String get labResultPublishCta;

  /// Lab result-entry — the secondary CTA (the draft is autosaved)
  ///
  /// In en, this message translates to:
  /// **'Save draft & close'**
  String get labResultSaveClose;

  /// Lab result-entry — the publish gate copy shown inline on an empty-report publish (D5-20)
  ///
  /// In en, this message translates to:
  /// **'Add at least one value or a report file to publish.'**
  String get labResultPublishGateBlocked;

  /// Lab result-entry — the re-auth publish confirm sheet title (AUTH-07)
  ///
  /// In en, this message translates to:
  /// **'Publish these results?'**
  String get labResultPublishTitle;

  /// Lab result-entry — the re-auth publish confirm sheet body
  ///
  /// In en, this message translates to:
  /// **'This posts {test} to the patient\'s record and notifies them and the ordering provider. Confirm it\'s complete — you can still publish a correction later.'**
  String labResultPublishBody(String test);

  /// Lab result-entry — the re-auth password field label (server-verified, C10)
  ///
  /// In en, this message translates to:
  /// **'Confirm your password'**
  String get labResultReauthLabel;

  /// Lab result-entry — the re-auth password field hint
  ///
  /// In en, this message translates to:
  /// **'Account password'**
  String get labResultReauthHint;

  /// Lab result-entry — the re-auth publish confirm button
  ///
  /// In en, this message translates to:
  /// **'Publish'**
  String get labResultPublishConfirm;

  /// Lab result-entry — the re-auth publish safe-default dismiss
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get labResultPublishCancel;

  /// Lab result-entry — snackbar after a successful (non-critical) publish
  ///
  /// In en, this message translates to:
  /// **'Results published — the patient and ordering provider were notified.'**
  String get labResultPublishedToast;

  /// Lab result-entry — snackbar after a successful critical publish (D5-17)
  ///
  /// In en, this message translates to:
  /// **'Critical result published — the patient and ordering provider were notified.'**
  String get labResultPublishedCritical;

  /// Lab result-entry — the server reauth_required rejection (C10/AUTH-07)
  ///
  /// In en, this message translates to:
  /// **'That password didn\'t match. The results were not published.'**
  String get labResultReauthFailed;

  /// Lab result-entry — generic publish failure (the draft is kept)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t publish — your draft is kept. Try again.'**
  String get labResultPublishError;

  /// Lab result-entry — a transient autosave failure (the value is kept)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save that change — it\'s kept locally. Try again.'**
  String get labResultSaveError;

  /// Lab result-entry — the load-draft error state
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this result draft. Try again.'**
  String get labResultLoadError;

  /// Lab result-entry — the offline message (entry continues; publish/attach need a connection)
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — keep entering; publishing needs a connection.'**
  String get labResultOfflineError;

  /// Debug jump-menu — an UNCLAIMED lab order detail (sign in as lab.tech@wumihealth.dev; tap Accept to reveal)
  ///
  /// In en, this message translates to:
  /// **'Lab order — claimable (pre-claim)'**
  String get debugScreenLabOrderClaimable;

  /// Debug jump-menu — an order PRE-ACCEPTED by the dev lab tech, opening straight into the revealed view
  ///
  /// In en, this message translates to:
  /// **'Lab order — accepted (revealed)'**
  String get debugScreenLabOrderAccepted;

  /// Debug jump-menu — the real result-entry grid on the accepted order 5a…a3
  ///
  /// In en, this message translates to:
  /// **'Lab result entry (grid)'**
  String get debugScreenLabResultEntry;

  /// Debug jump-menu — the lab Results tab (my-work list; sign in as lab.tech@wumihealth.dev)
  ///
  /// In en, this message translates to:
  /// **'Lab · Results tab (my work)'**
  String get debugScreenLabResults;

  /// Lab Results tab — screen title
  ///
  /// In en, this message translates to:
  /// **'My results'**
  String get labResultsTitle;

  /// Lab Results tab — search field placeholder
  ///
  /// In en, this message translates to:
  /// **'Search by App-ID, test or date'**
  String get labResultsSearchHint;

  /// Lab Results tab — the 'All statuses' filter chip
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get labResultsFilterAll;

  /// Report status — an unpublished draft report (used for both the filter chip and the row status chip)
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get labReportStatusDraft;

  /// Report status — a preliminary/interim report (filter chip + status chip)
  ///
  /// In en, this message translates to:
  /// **'Preliminary'**
  String get labReportStatusPreliminary;

  /// Report status — a published/final report (filter chip + status chip)
  ///
  /// In en, this message translates to:
  /// **'Final'**
  String get labReportStatusFinal;

  /// Laboratory report workflow
  ///
  /// In en, this message translates to:
  /// **'No measurements are configured for this order. Check the laboratory catalog.'**
  String get labResultUnmappedOrder;

  /// Laboratory report workflow
  ///
  /// In en, this message translates to:
  /// **'Complete all required measurements in the configured units before releasing this report.'**
  String get labResultIncompletePanel;

  /// Laboratory report workflow
  ///
  /// In en, this message translates to:
  /// **'Amended'**
  String get labPublishedAmended;

  /// Laboratory report workflow
  ///
  /// In en, this message translates to:
  /// **'Corrected'**
  String get labPublishedCorrected;

  /// Laboratory report workflow
  ///
  /// In en, this message translates to:
  /// **'Appended'**
  String get labPublishedAppended;

  /// Laboratory report workflow
  ///
  /// In en, this message translates to:
  /// **'Collected'**
  String get labPublishedCollected;

  /// Laboratory report workflow
  ///
  /// In en, this message translates to:
  /// **'Issued'**
  String get labPublishedIssued;

  /// Laboratory report workflow
  ///
  /// In en, this message translates to:
  /// **'Laboratory conclusion'**
  String get labPublishedConclusion;

  /// Laboratory report workflow
  ///
  /// In en, this message translates to:
  /// **'This report was released without a readable result or attachment. Contact the laboratory to verify it.'**
  String get labPublishedMissingPayload;

  /// Laboratory report workflow
  ///
  /// In en, this message translates to:
  /// **'Report attachment'**
  String get labPublishedAttachment;

  /// Laboratory report workflow
  ///
  /// In en, this message translates to:
  /// **'Value unavailable'**
  String get labPublishedValueUnavailable;

  /// Lab Results tab — the affordance on a Draft row that reopens the result grid
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get labResultsResume;

  /// Lab Results tab — empty-state title (no reports at all)
  ///
  /// In en, this message translates to:
  /// **'No results yet'**
  String get labResultsEmptyTitle;

  /// Lab Results tab — empty-state body
  ///
  /// In en, this message translates to:
  /// **'Orders you accept and start will show here as drafts.'**
  String get labResultsEmptyBody;

  /// Lab Results tab — empty state when filtered to Final
  ///
  /// In en, this message translates to:
  /// **'No published results yet'**
  String get labResultsFinalEmptyTitle;

  /// Lab Results tab — Final-filter empty body
  ///
  /// In en, this message translates to:
  /// **'Results you publish will appear here.'**
  String get labResultsFinalEmptyBody;

  /// Lab Results tab — empty state when a search matches nothing
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get labResultsSearchEmptyTitle;

  /// Lab Results tab — search-empty body
  ///
  /// In en, this message translates to:
  /// **'No results match your search.'**
  String get labResultsSearchEmptyBody;

  /// Lab Results tab — load error state
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your results. Check your connection and tap Retry.'**
  String get labResultsError;

  /// Lab Results tab — retry button
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get labResultsRetry;

  /// Lab Results tab — the App-ID sub-line label (App-ID only, D5-31)
  ///
  /// In en, this message translates to:
  /// **'ID {appId}'**
  String labResultsAppIdShort(String appId);

  /// Generic — clear a search / input field
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get commonClear;

  /// Lab home — the notification bell's semantic label with an unread count (screen-reader)
  ///
  /// In en, this message translates to:
  /// **'{label}, {count} unread'**
  String labInboxNotificationsUnread(String label, int count);

  /// Section header for the lab (Phase 5) screen jump list in the debug menu
  ///
  /// In en, this message translates to:
  /// **'Lab (Phase 5)'**
  String get debugLabSection;

  /// Debug jump-menu — the realtime lab-order inbox (sign in as lab.tech@wumihealth.dev)
  ///
  /// In en, this message translates to:
  /// **'Lab inbox (realtime)'**
  String get debugScreenLabInbox;

  /// Debug jump-menu — the throwaway postgres_changes subscribe spike
  ///
  /// In en, this message translates to:
  /// **'Lab realtime spike (Task 1)'**
  String get debugScreenLabRealtimeSpike;

  /// Pharmacist home stat tile — prescription queue (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get pharmacistStatQueue;

  /// Pharmacist home stat tile — filled today (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Filled'**
  String get pharmacistStatFilled;

  /// Pharmacist home primary placeholder card title
  ///
  /// In en, this message translates to:
  /// **'Prescription queue'**
  String get pharmacistPrimaryCardTitle;

  /// Pharmacist home primary placeholder card helper
  ///
  /// In en, this message translates to:
  /// **'Prescriptions to fill appear here once pharmacies are connected.'**
  String get pharmacistPrimaryCardHelper;

  /// Pharmacist quick-action — fill prescription (placeholder)
  ///
  /// In en, this message translates to:
  /// **'Fill prescription'**
  String get pharmacistActionFill;

  /// Pharmacist quick-action — inventory (placeholder)
  ///
  /// In en, this message translates to:
  /// **'Inventory'**
  String get pharmacistActionInventory;

  /// Pharmacy inbox — New lane header + stat tile (unclaimed prescriptions)
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get pharmacyInboxLaneNew;

  /// Pharmacy inbox — In-progress lane header + stat tile (accepted by this pharmacy)
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get pharmacyInboxLaneInProgress;

  /// Pharmacy inbox — On-hold lane header + stat tile (awaiting stock/patient)
  ///
  /// In en, this message translates to:
  /// **'On hold'**
  String get pharmacyInboxLaneOnHold;

  /// Pharmacy inbox — pinned triage strip header; count = STAT/urgent New scripts
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Needs attention} =1{Needs attention · 1 urgent} other{Needs attention · {count} urgent}}'**
  String pharmacyInboxNeedsAttention(int count);

  /// Pharmacy inbox — the buffered realtime 'N new prescriptions' pill (D6-26)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new prescription} other{{count} new prescriptions}}'**
  String pharmacyInboxNewPrescriptions(int count);

  /// Pharmacy inbox — inline claim button on a New row
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get pharmacyInboxAccept;

  /// Pharmacy inbox — snackbar after a winning claim
  ///
  /// In en, this message translates to:
  /// **'Prescription accepted — details unlocked below.'**
  String get pharmacyInboxAcceptSuccess;

  /// Pharmacy inbox — snackbar when the claim loses (the row is removed)
  ///
  /// In en, this message translates to:
  /// **'Another pharmacy just accepted this prescription.'**
  String get pharmacyInboxAcceptLost;

  /// Pharmacy inbox — snackbar when the claim RPC fails (transport/permission)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t accept this prescription. Check your connection and try again.'**
  String get pharmacyInboxAcceptError;

  /// Pharmacy inbox — quiet inline affordance on a realtime socket drop (keeps last-good queue)
  ///
  /// In en, this message translates to:
  /// **'Reconnecting…'**
  String get pharmacyInboxReconnecting;

  /// Pharmacy inbox — empty-state heading
  ///
  /// In en, this message translates to:
  /// **'No incoming prescriptions'**
  String get pharmacyInboxEmptyTitle;

  /// Pharmacy inbox — empty-state body
  ///
  /// In en, this message translates to:
  /// **'New prescriptions appear here the moment a prescriber sends one.'**
  String get pharmacyInboxEmptyBody;

  /// Pharmacy inbox — error-state heading
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh the queue'**
  String get pharmacyInboxErrorTitle;

  /// Pharmacy inbox — error-state body
  ///
  /// In en, this message translates to:
  /// **'Showing the last-loaded prescriptions. Check your connection and tap Retry.'**
  String get pharmacyInboxErrorBody;

  /// Pharmacy inbox — error-state retry button
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get pharmacyInboxRetry;

  /// Pharmacy inbox — dense row sub-line (coarse drug class + placed time; NO patient name, NO drug name, D6-28)
  ///
  /// In en, this message translates to:
  /// **'{category} · {time}'**
  String pharmacyInboxRowMeta(String category, String time);

  /// Pharmacy inbox — semantic label for the cosmetic header notification bell (P10 owns the center; honest 'coming soon')
  ///
  /// In en, this message translates to:
  /// **'Notifications — coming soon'**
  String get pharmacyInboxNotificationsLabel;

  /// Pharmacy home — the DF-76 honest disabled Inventory placeholder tile label
  ///
  /// In en, this message translates to:
  /// **'Inventory'**
  String get pharmacyInboxInventory;

  /// Pharmacy home — the DF-76 Inventory placeholder 'Coming later' chip
  ///
  /// In en, this message translates to:
  /// **'Coming later'**
  String get pharmacyInboxComingLater;

  /// Section header for the pharmacy (Phase 6) screen jump list in the debug menu
  ///
  /// In en, this message translates to:
  /// **'Pharmacy (Phase 6)'**
  String get debugPharmacySection;

  /// Debug jump-menu — the realtime pharmacy prescription inbox (sign in as pharmacist@wumihealth.dev)
  ///
  /// In en, this message translates to:
  /// **'Pharmacy inbox (realtime)'**
  String get debugScreenPharmacyInbox;

  /// Debug jump-menu — the throwaway pharmacy_inbox_feed postgres_changes subscribe spike
  ///
  /// In en, this message translates to:
  /// **'Pharmacy realtime spike (Task 1)'**
  String get debugScreenPharmacyRealtimeSpike;

  /// Prescription detail — app-bar title
  ///
  /// In en, this message translates to:
  /// **'Prescription'**
  String get pharmacyRxDetailTitle;

  /// Prescription detail — the open/reveal error-state message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this prescription. Check your connection and tap Retry.'**
  String get pharmacyRxOpenError;

  /// Prescription detail — a decline/hold action failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t complete that action. Check your connection and try again.'**
  String get pharmacyRxActionError;

  /// Prescription detail — the pre-claim masked hint (drug + instructions + demographics stay hidden, D6-28)
  ///
  /// In en, this message translates to:
  /// **'Details unlock after you accept.'**
  String get pharmacyRxPreClaimHint;

  /// Prescription detail — the pre-claim primary Accept CTA (atomic claim → audited reveal)
  ///
  /// In en, this message translates to:
  /// **'Accept prescription'**
  String get pharmacyRxAcceptCta;

  /// Prescription detail — the post-claim 'Accepted by you' status chip
  ///
  /// In en, this message translates to:
  /// **'Accepted by you'**
  String get pharmacyRxAcceptedChip;

  /// Prescription detail — the revealed structured-dosage row label
  ///
  /// In en, this message translates to:
  /// **'Dosage'**
  String get pharmacyRxDosageLabel;

  /// Prescription detail — the revealed decrypted-instructions row label
  ///
  /// In en, this message translates to:
  /// **'Instructions'**
  String get pharmacyRxInstructionsLabel;

  /// Prescription detail — honest copy when the prescriber gave no free-text instructions
  ///
  /// In en, this message translates to:
  /// **'No instructions were provided.'**
  String get pharmacyRxInstructionsEmpty;

  /// Prescription detail — the revealed patient age fragment (D6-29)
  ///
  /// In en, this message translates to:
  /// **'{age} yrs'**
  String pharmacyRxAgeYears(int age);

  /// Prescription detail — the App-ID meta-row label (the only patient reference, D6-28)
  ///
  /// In en, this message translates to:
  /// **'App-ID'**
  String get pharmacyRxMetaAppId;

  /// Prescription detail — the authored-on meta-row label
  ///
  /// In en, this message translates to:
  /// **'Placed'**
  String get pharmacyRxMetaPlaced;

  /// Prescription detail — the refills meta-row label (D6-13)
  ///
  /// In en, this message translates to:
  /// **'Refills'**
  String get pharmacyRxMetaRefills;

  /// Prescription detail — refills-allowed value (the audited read returns refills_allowed only; the dispensed count is not part of this read)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No refills} =1{1 refill} other{{count} refills}}'**
  String pharmacyRxRefillsValue(int count);

  /// Prescription detail — the duration fragment of the structured dosage line
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String pharmacyRxDurationDays(num count);

  /// Prescription detail — the post-claim primary CTA routing to the dispense screen (06-11)
  ///
  /// In en, this message translates to:
  /// **'Dispense…'**
  String get pharmacyRxDispenseCta;

  /// Prescription detail — the secondary Put-on-hold action
  ///
  /// In en, this message translates to:
  /// **'Put on hold'**
  String get pharmacyRxHoldCta;

  /// Prescription detail — the secondary Decline action (opens the required-reason sheet)
  ///
  /// In en, this message translates to:
  /// **'Decline…'**
  String get pharmacyRxDeclineCta;

  /// Prescription detail — the decline confirm sheet title
  ///
  /// In en, this message translates to:
  /// **'Decline this prescription?'**
  String get pharmacyRxDeclineTitle;

  /// Prescription detail — the decline confirm sheet body (D6-03/D6-22)
  ///
  /// In en, this message translates to:
  /// **'Give a reason (e.g. out of stock, needs clarification, wrong item). The prescriber is notified and the prescription is returned.'**
  String get pharmacyRxDeclineBody;

  /// Prescription detail — the decline reason field hint
  ///
  /// In en, this message translates to:
  /// **'Reason for declining'**
  String get pharmacyRxDeclineHint;

  /// Prescription detail — the decline reason min-length helper (mirrors the RPC ≥10 guard)
  ///
  /// In en, this message translates to:
  /// **'At least 10 characters.'**
  String get pharmacyRxDeclineMinHint;

  /// Prescription detail — the destructive decline confirm button (errorRed)
  ///
  /// In en, this message translates to:
  /// **'Decline prescription'**
  String get pharmacyRxDeclineConfirm;

  /// Prescription detail — the safe-default dismiss on the decline sheet
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get pharmacyRxDeclineCancel;

  /// Prescription detail — the decline success toast
  ///
  /// In en, this message translates to:
  /// **'Prescription declined — the prescriber was notified.'**
  String get pharmacyRxDeclinedToast;

  /// Prescription detail — the on-hold confirm sheet title
  ///
  /// In en, this message translates to:
  /// **'Put this prescription on hold?'**
  String get pharmacyRxHoldTitle;

  /// Prescription detail — the on-hold confirm sheet body (D6-03)
  ///
  /// In en, this message translates to:
  /// **'Use this while you wait on stock or the patient. It stays yours; the prescriber is notified.'**
  String get pharmacyRxHoldBody;

  /// Prescription detail — the on-hold confirm button
  ///
  /// In en, this message translates to:
  /// **'Put on hold'**
  String get pharmacyRxHoldConfirm;

  /// Prescription detail — the safe-default dismiss on the on-hold sheet
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get pharmacyRxHoldCancel;

  /// Prescription detail — the on-hold success toast
  ///
  /// In en, this message translates to:
  /// **'Prescription on hold — the prescriber was notified.'**
  String get pharmacyRxHeldToast;

  /// Dispense screen — app-bar title (06-10 registers a placeholder route with this title; 06-11 swaps in the real dispense screen)
  ///
  /// In en, this message translates to:
  /// **'Dispense'**
  String get pharmacyDispenseTitle;

  /// Debug jump-menu — an unclaimed prescription opening the masked pre-claim card + Accept (sign in as pharmacist@wumihealth.dev)
  ///
  /// In en, this message translates to:
  /// **'Prescription — claimable (pre-claim)'**
  String get debugScreenPharmacyRxClaimable;

  /// Debug jump-menu — a prescription this pharmacy has accepted, opening straight into the revealed detail
  ///
  /// In en, this message translates to:
  /// **'Prescription — accepted (revealed)'**
  String get debugScreenPharmacyRxAccepted;

  /// Debug jump-menu — the dispense screen for the accepted simvastatin script, whose safety check yields a Contraindicated hard-stop + a Moderate duplicate + a reduced-coverage warning
  ///
  /// In en, this message translates to:
  /// **'Dispense — RX-02 safety panel (tier mix)'**
  String get debugScreenPharmacyDispense;

  /// RX-02 interaction-safety panel — the section header
  ///
  /// In en, this message translates to:
  /// **'Safety checks'**
  String get safetyPanelHeader;

  /// RX-02 panel — the loading/skeleton line while the check runs
  ///
  /// In en, this message translates to:
  /// **'Running safety checks…'**
  String get safetyPanelRunning;

  /// RX-02 panel — the all-clear confirmation row title (also shown when the only findings were minor)
  ///
  /// In en, this message translates to:
  /// **'No interactions found'**
  String get safetyAllClearTitle;

  /// RX-02 panel — the all-clear honest sub-line confirming what actually ran
  ///
  /// In en, this message translates to:
  /// **'Checked allergies, active medicines, and duplicate therapy.'**
  String get safetyAllClearSubline;

  /// RX-02 panel — the D6-36 honesty note, always shown
  ///
  /// In en, this message translates to:
  /// **'Checks cover your Wumi Health prescriptions — not medicines obtained elsewhere.'**
  String get safetyHonestyNote;

  /// RX-02 panel — the D6-37 passive coverage warning; shown when hidden/vaulted records were excluded, without revealing what or which; never blocks
  ///
  /// In en, this message translates to:
  /// **'Some records you have hidden may not be included in these checks.'**
  String get safetyCoverageWarning;

  /// RX-02 panel — the fail-closed error title when the check could not run
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t run the safety checks'**
  String get safetyFailClosedTitle;

  /// RX-02 panel — the fail-closed error body (never a blind dispense)
  ///
  /// In en, this message translates to:
  /// **'Dispensing is paused until they finish — tap Retry.'**
  String get safetyFailClosedBody;

  /// RX-02 panel — the fail-closed body when the read-back of the patient's other records was not permitted (coverage.record_access = denied); mirrors the server's safety_check_failed
  ///
  /// In en, this message translates to:
  /// **'This patient\'s records couldn\'t be read for the safety check, so dispensing is paused.'**
  String get safetyRecordAccessDeniedBody;

  /// RX-02 panel (D6-09 prescribe-time advisory variant) — the fail-closed body: the check couldn't run, but prescribing is not blocked (the allergy engine still gates); never says 'dispensing is paused'
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t run the interaction checks. You can still prescribe — the allergy check applies — or tap Retry.'**
  String get safetyAdvisoryFailClosedBody;

  /// RX-02 panel — the retry button on the fail-closed state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get safetyRetry;

  /// RX-02 panel — the contraindicated tier pill label
  ///
  /// In en, this message translates to:
  /// **'Contraindicated'**
  String get safetyTierContraindicated;

  /// RX-02 panel — the contraindicated hard-stop hoist banner pill label
  ///
  /// In en, this message translates to:
  /// **'Contraindicated — do not dispense'**
  String get safetyTierContraindicatedHoist;

  /// RX-02 panel — the major tier pill label
  ///
  /// In en, this message translates to:
  /// **'Major'**
  String get safetyTierMajor;

  /// RX-02 panel — the moderate tier pill label (renders, never gates)
  ///
  /// In en, this message translates to:
  /// **'Moderate'**
  String get safetyTierModerate;

  /// RX-02 panel — the pill label for an unresolved product (gates like Major, M4)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t verify this product'**
  String get safetyKindUnresolved;

  /// RX-02 panel — the pair line for a finding (drug + drug, drug + allergen, or duplicate)
  ///
  /// In en, this message translates to:
  /// **'{a} + {b}'**
  String safetyPair(String a, String b);

  /// RX-02 panel — the source locator caption under a finding
  ///
  /// In en, this message translates to:
  /// **'Source: {source}'**
  String safetySourceLabel(String source);

  /// RX-02 panel — the Major-finding affordance that opens the coded reason picker
  ///
  /// In en, this message translates to:
  /// **'Record a reason'**
  String get safetyActionRecordReason;

  /// RX-02 panel — the chip shown on a Major finding once a coded reason is recorded
  ///
  /// In en, this message translates to:
  /// **'Reason recorded'**
  String get safetyReasonRecorded;

  /// RX-02 panel — re-open the coded reason picker to change a recorded reason
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get safetyChangeReason;

  /// RX-02 panel — the inline gate reason above the disabled CTA when a contraindication is present
  ///
  /// In en, this message translates to:
  /// **'Dispensing is blocked by a contraindication. Decline the prescription, or ask the prescriber to change it.'**
  String get safetyGateContraindicated;

  /// RX-02 panel — the inline gate reason above the disabled CTA when a Major/unresolved finding still needs a recorded reason
  ///
  /// In en, this message translates to:
  /// **'Record a reason on each flagged interaction to dispense.'**
  String get safetyGateNeedsReason;

  /// RX-02 panel — the inline gate reason above the disabled CTA when the check could not run
  ///
  /// In en, this message translates to:
  /// **'Dispensing is paused until the safety checks finish.'**
  String get safetyGateFailClosed;

  /// RX-02 coded reason picker — the sheet title
  ///
  /// In en, this message translates to:
  /// **'Record a reason'**
  String get safetyReasonSheetTitle;

  /// RX-02 coded reason picker — the intro line
  ///
  /// In en, this message translates to:
  /// **'Choose the reason you\'re dispensing despite this interaction. This is recorded on the dispense.'**
  String get safetyReasonSheetIntro;

  /// RX-02 coded reason picker — the optional free-text note field label
  ///
  /// In en, this message translates to:
  /// **'Add a note (optional)'**
  String get safetyReasonNoteLabel;

  /// RX-02 coded reason picker — the optional note field hint
  ///
  /// In en, this message translates to:
  /// **'Any extra context for the record'**
  String get safetyReasonNoteHint;

  /// RX-02 coded reason picker — confirm button
  ///
  /// In en, this message translates to:
  /// **'Save reason'**
  String get safetyReasonConfirm;

  /// RX-02 coded reason picker — cancel button
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get safetyReasonCancel;

  /// RX-02 coded reason option (D6-46) — one-tap prescriber-already-reviewed
  ///
  /// In en, this message translates to:
  /// **'The prescriber has reviewed and approved this'**
  String get safetyReasonPrescriberReviewed;

  /// RX-02 coded reason option — the pharmacist followed the finding's own per-pair action line
  ///
  /// In en, this message translates to:
  /// **'I\'ve acted on the guidance above'**
  String get safetyReasonActedOnGuidance;

  /// RX-02 coded reason option — accountable clinical-judgement category
  ///
  /// In en, this message translates to:
  /// **'The benefit outweighs the risk for this patient'**
  String get safetyReasonBenefitOutweighs;

  /// RX-02 coded reason option — accountable clinical-judgement category
  ///
  /// In en, this message translates to:
  /// **'Patient counselled; monitoring arranged'**
  String get safetyReasonPatientCounselled;

  /// RX-02 coded reason option (unresolved kind) — product identity confirmed from the packaging
  ///
  /// In en, this message translates to:
  /// **'Confirmed the active ingredient from the pack'**
  String get safetyReasonProductConfirmedPack;

  /// RX-02 coded reason option (unresolved kind) — product confirmed with the prescriber
  ///
  /// In en, this message translates to:
  /// **'Confirmed the product with the prescriber'**
  String get safetyReasonProductConfirmedPrescriber;

  /// Dispense screen — the app-bar lifecycle chip for a claimed script
  ///
  /// In en, this message translates to:
  /// **'Accepted'**
  String get pharmacyDispenseAcceptedChip;

  /// Dispense screen — the quiet auto-save note under the app bar
  ///
  /// In en, this message translates to:
  /// **'Draft saved'**
  String get pharmacyDispenseDraftSaved;

  /// Dispense screen — the patient age/sex meta line
  ///
  /// In en, this message translates to:
  /// **'{age} yrs · {sex}'**
  String pharmacyDispenseAgeSex(int age, String sex);

  /// Dispense screen — shown when the prescriber gave no free-text instructions
  ///
  /// In en, this message translates to:
  /// **'No extra instructions.'**
  String get pharmacyDispenseInstructionsEmpty;

  /// Dispense screen — the dispense-form section header
  ///
  /// In en, this message translates to:
  /// **'Dispense'**
  String get pharmacyDispenseFormSection;

  /// Dispense screen — the quantity field label
  ///
  /// In en, this message translates to:
  /// **'Quantity dispensed'**
  String get pharmacyDispenseQuantityLabel;

  /// Dispense screen — the quantity field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. 30'**
  String get pharmacyDispenseQuantityHint;

  /// Dispense screen — the dispense-unit field label
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get pharmacyDispenseUnitLabel;

  /// Dispense screen — the dispense-unit field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. tablet'**
  String get pharmacyDispenseUnitHint;

  /// Dispense screen — the quantity required-field validator
  ///
  /// In en, this message translates to:
  /// **'Enter a quantity to dispense.'**
  String get pharmacyDispenseQuantityRequired;

  /// Dispense screen — the quantity numeric validator
  ///
  /// In en, this message translates to:
  /// **'Enter a valid number.'**
  String get pharmacyDispenseQuantityInvalid;

  /// Dispense screen — the unit required-field validator
  ///
  /// In en, this message translates to:
  /// **'Enter the unit (e.g. tablet).'**
  String get pharmacyDispenseUnitRequired;

  /// Dispense screen — the refill context line
  ///
  /// In en, this message translates to:
  /// **'Fill {fill} of {total}'**
  String pharmacyDispenseRefillContext(int fill, int total);

  /// Dispense screen — the open-ended (no fixed quantity) dispense counter
  ///
  /// In en, this message translates to:
  /// **'Dispensed {count}×'**
  String pharmacyDispenseDispensedCount(int count);

  /// Dispense screen — shown when the refills are exhausted
  ///
  /// In en, this message translates to:
  /// **'No refills left on this prescription.'**
  String get pharmacyDispenseNoRefills;

  /// Dispense screen — the substitution section header
  ///
  /// In en, this message translates to:
  /// **'Substitution'**
  String get pharmacyDispenseSubstitutionSection;

  /// Dispense screen — the substitution / dispensed-brand field label
  ///
  /// In en, this message translates to:
  /// **'Dispensed product (if substituted)'**
  String get pharmacyDispenseSubstitutionLabel;

  /// Dispense screen — the substitution helper copy (D6-14)
  ///
  /// In en, this message translates to:
  /// **'Dispensing something other than the prescribed generic? Record the exact product (e.g. Augmentin 625mg).'**
  String get pharmacyDispenseSubstitutionHelper;

  /// Dispense screen — the primary CTA
  ///
  /// In en, this message translates to:
  /// **'Dispense medication'**
  String get pharmacyDispenseCta;

  /// Dispense screen — the secondary save-and-close action (the in-progress draft is kept)
  ///
  /// In en, this message translates to:
  /// **'Save & close'**
  String get pharmacyDispenseSaveClose;

  /// Dispense re-auth sheet — title (D6-18/AUTH-07)
  ///
  /// In en, this message translates to:
  /// **'Dispense this medication?'**
  String get pharmacyDispenseReauthTitle;

  /// Dispense re-auth sheet — body
  ///
  /// In en, this message translates to:
  /// **'This records a dispense of {drug} to the patient\'s record and notifies them and the prescriber. Confirm your password to continue.'**
  String pharmacyDispenseReauthBody(String drug);

  /// Dispense re-auth sheet — password field label
  ///
  /// In en, this message translates to:
  /// **'Confirm your password'**
  String get pharmacyDispenseReauthLabel;

  /// Dispense re-auth sheet — password field hint
  ///
  /// In en, this message translates to:
  /// **'Your account password'**
  String get pharmacyDispenseReauthHint;

  /// Dispense re-auth sheet — confirm button
  ///
  /// In en, this message translates to:
  /// **'Dispense'**
  String get pharmacyDispenseReauthConfirm;

  /// Dispense re-auth sheet — the safe-default dismiss
  ///
  /// In en, this message translates to:
  /// **'Keep reviewing'**
  String get pharmacyDispenseReauthCancel;

  /// Dispense screen — the full-fill success toast
  ///
  /// In en, this message translates to:
  /// **'Dispensed — the patient and prescriber have been notified. Marked fulfilled.'**
  String get pharmacyDispensedFullToast;

  /// Dispense screen — the partial-fill success toast
  ///
  /// In en, this message translates to:
  /// **'Partial fill recorded — the prescription stays open for the balance.'**
  String get pharmacyDispensedPartialToast;

  /// Dispense error — the re-auth failed
  ///
  /// In en, this message translates to:
  /// **'That password wasn\'t right. Dispensing needs you to confirm your password.'**
  String get pharmacyDispenseErrorReauth;

  /// Dispense error — a contraindicated finding blocked the dispense
  ///
  /// In en, this message translates to:
  /// **'Dispensing is blocked by a contraindication.'**
  String get pharmacyDispenseErrorContraindicated;

  /// Dispense error — a Major/unresolved finding lacked a recorded reason
  ///
  /// In en, this message translates to:
  /// **'Record a reason on each flagged interaction before dispensing.'**
  String get pharmacyDispenseErrorUnacked;

  /// Dispense error — the preview→submit safety digest drifted (H8)
  ///
  /// In en, this message translates to:
  /// **'The safety checks changed — please review them again.'**
  String get pharmacyDispenseErrorFindingsChanged;

  /// Dispense error — the safety check could not run (fail-closed)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t run the safety checks. Dispensing is paused — tap Retry.'**
  String get pharmacyDispenseErrorSafetyFailed;

  /// Dispense error — refills exhausted
  ///
  /// In en, this message translates to:
  /// **'No refills left on this prescription.'**
  String get pharmacyDispenseErrorNoRefills;

  /// Dispense error — the quantity exceeds the authorised fill
  ///
  /// In en, this message translates to:
  /// **'That\'s more than the prescription allows.'**
  String get pharmacyDispenseErrorOverDispense;

  /// Dispense error — the script was cancelled/completed/etc. under the lock
  ///
  /// In en, this message translates to:
  /// **'This prescription can no longer be dispensed.'**
  String get pharmacyDispenseErrorNotDispensable;

  /// Dispense error — past the prescription validity
  ///
  /// In en, this message translates to:
  /// **'This prescription has expired.'**
  String get pharmacyDispenseErrorExpired;

  /// Dispense error — the dispense unit mismatched the script's unit
  ///
  /// In en, this message translates to:
  /// **'The unit doesn\'t match this prescription\'s dispensing unit.'**
  String get pharmacyDispenseErrorUnit;

  /// Dispense error — the caller does not hold this prescription
  ///
  /// In en, this message translates to:
  /// **'You can\'t dispense this prescription.'**
  String get pharmacyDispenseErrorNotAuthorized;

  /// Dispense error — offline (the draft is kept)
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — dispensing needs a connection. Your entries are saved.'**
  String get pharmacyDispenseErrorOffline;

  /// Dispense error — a generic failure (never loses input)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t record this dispense right now. Your entries and safety acknowledgements are saved — check your connection and try again.'**
  String get pharmacyDispenseErrorGeneric;

  /// Dispense screen — the load-failure error state
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this dispense. Check your connection and tap Retry.'**
  String get pharmacyDispenseLoadError;

  /// Dispense screen — the section header over the fill history (past dispenses on this script)
  ///
  /// In en, this message translates to:
  /// **'Dispense history'**
  String get pharmacyDispenseFillsSection;

  /// Dispense screen — a completed fill's status chip (UI-SPEC §3, D6-15/16)
  ///
  /// In en, this message translates to:
  /// **'Dispensed'**
  String get pharmacyDispenseFillDispensedChip;

  /// Dispense screen — an entered-in-error fill's status chip (UI-SPEC §3, D6-17)
  ///
  /// In en, this message translates to:
  /// **'Corrected'**
  String get pharmacyDispenseFillCorrectedChip;

  /// Dispense screen — the destructive affordance on a completed fill that opens the correction confirm sheet (D6-17)
  ///
  /// In en, this message translates to:
  /// **'Correct a dispense'**
  String get pharmacyDispenseFillCorrectCta;

  /// Correct-a-dispense confirm sheet — title (UI-SPEC §3, D6-17)
  ///
  /// In en, this message translates to:
  /// **'Correct this dispense?'**
  String get pharmacyCorrectDispenseTitle;

  /// Correct-a-dispense confirm sheet — body (UI-SPEC §3, D6-17)
  ///
  /// In en, this message translates to:
  /// **'This marks the dispense entered-in-error and reopens the prescription — the record keeps an audit trail; this can\'t be undone.'**
  String get pharmacyCorrectDispenseBody;

  /// Correct-a-dispense confirm sheet — the destructive confirm button (UI-SPEC §3)
  ///
  /// In en, this message translates to:
  /// **'Correct dispense'**
  String get pharmacyCorrectDispenseConfirm;

  /// Correct-a-dispense confirm sheet — the safe-default dismiss (UI-SPEC §3)
  ///
  /// In en, this message translates to:
  /// **'Keep it'**
  String get pharmacyCorrectDispenseCancel;

  /// Dispense screen — the correction success toast (D6-17)
  ///
  /// In en, this message translates to:
  /// **'Dispense corrected — marked entered-in-error.'**
  String get pharmacyCorrectDispenseToast;

  /// Debug jump-menu — the pharmacist Prescriptions tab (my-work list; sign in as pharmacist@wumihealth.dev)
  ///
  /// In en, this message translates to:
  /// **'Pharmacy · Prescriptions tab (my work)'**
  String get debugScreenPharmacyPrescriptions;

  /// Pharmacist Prescriptions tab — screen title (D6-24)
  ///
  /// In en, this message translates to:
  /// **'My prescriptions'**
  String get pharmacyRxTabTitle;

  /// Prescriptions tab — search field placeholder
  ///
  /// In en, this message translates to:
  /// **'Search by App-ID, drug or date'**
  String get pharmacyRxSearchHint;

  /// Prescriptions tab — the Pending filter chip (default)
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get pharmacyRxFilterPending;

  /// Prescriptions tab — the Partially-filled filter chip
  ///
  /// In en, this message translates to:
  /// **'Partially filled'**
  String get pharmacyRxFilterPartial;

  /// Prescriptions tab — the Dispensed filter chip
  ///
  /// In en, this message translates to:
  /// **'Dispensed'**
  String get pharmacyRxFilterDispensed;

  /// Prescriptions tab — the Declined filter chip
  ///
  /// In en, this message translates to:
  /// **'Declined'**
  String get pharmacyRxFilterDeclined;

  /// Prescriptions tab — a claimed-but-not-yet-dispensed row's status chip
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get pharmacyRxStatusPending;

  /// Prescriptions tab — an on-hold row's status chip (awaiting stock/patient, D6-03)
  ///
  /// In en, this message translates to:
  /// **'On hold'**
  String get pharmacyRxStatusOnHold;

  /// Prescriptions tab — a partially-filled row's status chip (D6-12)
  ///
  /// In en, this message translates to:
  /// **'Partially filled'**
  String get pharmacyRxStatusPartial;

  /// Prescriptions tab — a fulfilled row's status chip (D6-15/16)
  ///
  /// In en, this message translates to:
  /// **'Dispensed'**
  String get pharmacyRxStatusDispensed;

  /// Prescriptions tab — a declined/cancelled row's status chip (D6-03)
  ///
  /// In en, this message translates to:
  /// **'Declined'**
  String get pharmacyRxStatusDeclined;

  /// Prescriptions tab — the affordance on a Partially-filled row that reopens the dispense screen (D6-12)
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get pharmacyRxResume;

  /// Prescriptions tab — the App-ID sub-line label (App-ID only)
  ///
  /// In en, this message translates to:
  /// **'ID {appId}'**
  String pharmacyRxAppIdShort(String appId);

  /// Prescriptions tab — a partial-fill balance sub-line (a unit is appended after, e.g. 'tablets')
  ///
  /// In en, this message translates to:
  /// **'{dispensed} of {total}'**
  String pharmacyRxPartialFill(String dispensed, String total);

  /// Prescriptions tab — empty-state title (no claimed scripts)
  ///
  /// In en, this message translates to:
  /// **'No prescriptions yet'**
  String get pharmacyRxEmptyTitle;

  /// Prescriptions tab — empty-state body
  ///
  /// In en, this message translates to:
  /// **'Scripts you accept and start dispensing show here.'**
  String get pharmacyRxEmptyBody;

  /// Prescriptions tab — empty state when filtered to Dispensed
  ///
  /// In en, this message translates to:
  /// **'No dispensed prescriptions yet'**
  String get pharmacyRxDispensedEmptyTitle;

  /// Prescriptions tab — Dispensed-filter empty body
  ///
  /// In en, this message translates to:
  /// **'Prescriptions you dispense will appear here.'**
  String get pharmacyRxDispensedEmptyBody;

  /// Prescriptions tab — empty state when a search matches nothing
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get pharmacyRxSearchEmptyTitle;

  /// Prescriptions tab — search-empty body
  ///
  /// In en, this message translates to:
  /// **'No prescriptions match your search.'**
  String get pharmacyRxSearchEmptyBody;

  /// Prescriptions tab — load error state
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your prescriptions. Check your connection and tap Retry.'**
  String get pharmacyRxError;

  /// Prescriptions tab — retry button
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get pharmacyRxRetry;

  /// Admin home stat tile — facility staff count (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Staff'**
  String get adminStatStaff;

  /// Admin home stat tile — pending approvals (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get adminStatPending;

  /// Admin home primary placeholder card title
  ///
  /// In en, this message translates to:
  /// **'Facility overview'**
  String get adminPrimaryCardTitle;

  /// Admin home primary placeholder card helper
  ///
  /// In en, this message translates to:
  /// **'Staff and facility activity appear here as your facility grows.'**
  String get adminPrimaryCardHelper;

  /// Admin quick-action — manage users (navigates to the real Plan 06 users list)
  ///
  /// In en, this message translates to:
  /// **'Manage users'**
  String get adminActionUsers;

  /// Admin quick-action — settings (placeholder)
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get adminActionSettings;

  /// Super-admin home stat tile — total users (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get superAdminStatUsers;

  /// Super-admin home stat tile — total facilities (0 in Phase 1)
  ///
  /// In en, this message translates to:
  /// **'Facilities'**
  String get superAdminStatFacilities;

  /// Super-admin home primary placeholder card title
  ///
  /// In en, this message translates to:
  /// **'Platform overview'**
  String get superAdminPrimaryCardTitle;

  /// Super-admin home primary placeholder card helper
  ///
  /// In en, this message translates to:
  /// **'Platform-wide activity appears here as the network grows.'**
  String get superAdminPrimaryCardHelper;

  /// Super-admin quick-action — all users (placeholder)
  ///
  /// In en, this message translates to:
  /// **'All users'**
  String get superAdminActionUsers;

  /// Super-admin quick-action — audit log (placeholder)
  ///
  /// In en, this message translates to:
  /// **'Audit log'**
  String get superAdminActionAudit;

  /// Generic title for a not-yet-built role-shell tab placeholder body
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get shellPlaceholderTitle;

  /// Generic body for a not-yet-built role-shell tab placeholder
  ///
  /// In en, this message translates to:
  /// **'This area arrives in a later update.'**
  String get shellPlaceholderBody;

  /// Debug jump-menu entry for the patient home shell
  ///
  /// In en, this message translates to:
  /// **'Patient Home'**
  String get debugScreenPatientHome;

  /// Debug jump-menu entry for the doctor home shell
  ///
  /// In en, this message translates to:
  /// **'Doctor Home'**
  String get debugScreenDoctorHome;

  /// Debug jump-menu entry for the nurse home shell
  ///
  /// In en, this message translates to:
  /// **'Nurse Home'**
  String get debugScreenNurseHome;

  /// Debug jump-menu entry for the lab home shell
  ///
  /// In en, this message translates to:
  /// **'Lab Home'**
  String get debugScreenLabHome;

  /// Debug jump-menu entry for the pharmacist home shell
  ///
  /// In en, this message translates to:
  /// **'Pharmacist Home'**
  String get debugScreenPharmacistHome;

  /// Debug jump-menu entry for the admin home shell
  ///
  /// In en, this message translates to:
  /// **'Admin Home'**
  String get debugScreenAdminHome;

  /// Debug jump-menu entry for the super-admin home shell
  ///
  /// In en, this message translates to:
  /// **'Super Admin Home'**
  String get debugScreenSuperAdminHome;

  /// Debug jump-menu entry for the patient health-card placeholder
  ///
  /// In en, this message translates to:
  /// **'Health Card (Placeholder)'**
  String get debugScreenHealthCard;

  /// Debug jump-menu entry for the patient records placeholder
  ///
  /// In en, this message translates to:
  /// **'Patient · Records (Placeholder)'**
  String get debugScreenPatientRecords;

  /// Debug jump-menu entry for the patient Profile hub (Plan 03-08)
  ///
  /// In en, this message translates to:
  /// **'Patient · Profile hub'**
  String get debugScreenPatientProfile;

  /// Debug jump-menu entry for the tiered profile-edit form (Plan 03-08)
  ///
  /// In en, this message translates to:
  /// **'Patient · Profile edit'**
  String get debugScreenProfileEdit;

  /// Section header for the role-shell jump list in the debug menu
  ///
  /// In en, this message translates to:
  /// **'Role shells'**
  String get debugRoleShellsSection;

  /// Title of the TOTP enrollment screen (UI-SPEC 3.1)
  ///
  /// In en, this message translates to:
  /// **'Set up two-factor authentication'**
  String get mfaSetupTitle;

  /// The stepper progress label on the MFA setup screen
  ///
  /// In en, this message translates to:
  /// **'Step {current} of {total}'**
  String mfaSetupStepLabel(int current, int total);

  /// Body copy for step 1 of MFA setup explaining the three enrollment paths
  ///
  /// In en, this message translates to:
  /// **'Scan with an authenticator app on another device — or, if it\'s on this phone, open it directly or paste the key.'**
  String get mfaSetupScanBody;

  /// Note shown to privileged staff that MFA is mandatory (D-50)
  ///
  /// In en, this message translates to:
  /// **'Two-factor authentication is required for your role.'**
  String get mfaSetupStaffNote;

  /// Button that fires the otpauth:// deep link to a same-device authenticator app
  ///
  /// In en, this message translates to:
  /// **'Open in authenticator app'**
  String get mfaSetupOpenInApp;

  /// Snackbar shown when the otpauth:// deep link cannot be opened
  ///
  /// In en, this message translates to:
  /// **'No authenticator app found — copy the setup key below.'**
  String get mfaSetupNoAuthenticatorApp;

  /// Label above the copyable manual TOTP setup key
  ///
  /// In en, this message translates to:
  /// **'Can\'t scan? Enter this setup key'**
  String get mfaSetupSecretLabel;

  /// Tooltip/label for the copy-secret button on MFA setup
  ///
  /// In en, this message translates to:
  /// **'Copy setup key'**
  String get mfaSetupCopyKey;

  /// Snackbar confirming the TOTP setup key was copied to the clipboard
  ///
  /// In en, this message translates to:
  /// **'Setup key copied'**
  String get mfaSetupKeyCopied;

  /// Primary button advancing from the QR step to the code-entry step
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get mfaSetupContinue;

  /// Label for the verify-enrollment 6-digit code field (step 2)
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit code from your app'**
  String get mfaSetupEnterCodeLabel;

  /// Primary button that verifies enrollment and turns on two-factor auth
  ///
  /// In en, this message translates to:
  /// **'Turn on 2FA'**
  String get mfaSetupVerifyCta;

  /// Button returning from the code-entry step to the QR step
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get mfaSetupBack;

  /// Error when the enrollment verification code is wrong (no timing leak)
  ///
  /// In en, this message translates to:
  /// **'That code didn\'t match. Open your authenticator app and enter the current 6-digit code.'**
  String get mfaSetupVerifyError;

  /// Error when the TOTP enroll call fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start two-factor setup. Please try again.'**
  String get mfaSetupEnrollError;

  /// Success heading after two-factor authentication is turned on
  ///
  /// In en, this message translates to:
  /// **'You\'re protected'**
  String get mfaSetupSuccessTitle;

  /// Success body after enrollment completes
  ///
  /// In en, this message translates to:
  /// **'Two-factor authentication is on.'**
  String get mfaSetupSuccessBody;

  /// Button that closes the MFA setup success step
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get mfaSetupDone;

  /// Title of the AAL2 login challenge screen (UI-SPEC 3.2)
  ///
  /// In en, this message translates to:
  /// **'Two-factor verification'**
  String get mfaChallengeTitle;

  /// Body copy on the MFA login challenge screen
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit code from your authenticator app.'**
  String get mfaChallengeBody;

  /// Error when the login-challenge code is wrong
  ///
  /// In en, this message translates to:
  /// **'Incorrect code. Try the current code from your authenticator app.'**
  String get mfaChallengeError;

  /// Text button linking to the (future) recovery-code flow
  ///
  /// In en, this message translates to:
  /// **'Use a recovery code'**
  String get mfaChallengeRecoveryLink;

  /// Snackbar shown when tapping the not-yet-built recovery-code link
  ///
  /// In en, this message translates to:
  /// **'Recovery codes coming in a later phase.'**
  String get mfaChallengeRecoverySoon;

  /// Shown if the challenge screen loads with no enrolled factor
  ///
  /// In en, this message translates to:
  /// **'No authenticator is set up for this account.'**
  String get mfaChallengeNoFactor;

  /// Title of the phone add+verify screen (UI-SPEC 3.3 / AUTH-08)
  ///
  /// In en, this message translates to:
  /// **'Add your phone number'**
  String get phoneAddTitle;

  /// Helper text under the phone-number field
  ///
  /// In en, this message translates to:
  /// **'We\'ll send a 6-digit code to confirm it.'**
  String get phoneAddHelper;

  /// Label for the phone-number input
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get phoneAddFieldLabel;

  /// Button that sends the phone verification code
  ///
  /// In en, this message translates to:
  /// **'Send code'**
  String get phoneAddSendCta;

  /// Button that verifies the phone code
  ///
  /// In en, this message translates to:
  /// **'Verify number'**
  String get phoneAddVerifyCta;

  /// Validation error for an invalid Pakistani mobile number
  ///
  /// In en, this message translates to:
  /// **'Enter a valid Pakistani mobile number (03XX-XXXXXXX).'**
  String get phoneAddInvalidNumber;

  /// Production InfoBanner: phone verification is built but the SMS gateway is not configured (DF-13)
  ///
  /// In en, this message translates to:
  /// **'SMS verification is coming soon. Use an authenticator app for two-step verification.'**
  String get phoneAddComingSoon;

  /// kDebugMode notice that the phone flow uses Supabase fixed test-OTP numbers
  ///
  /// In en, this message translates to:
  /// **'Dev mode: using Supabase test OTP (config.toml [auth.sms.test_otp]).'**
  String get phoneAddDevModeNotice;

  /// Confirmation that the phone number was verified
  ///
  /// In en, this message translates to:
  /// **'Phone number verified.'**
  String get phoneAddVerifiedNotice;

  /// Error when sending the phone OTP fails (dev)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send the code. Please try again.'**
  String get phoneAddSendError;

  /// Error when the phone verification code is wrong
  ///
  /// In en, this message translates to:
  /// **'That code is incorrect or has expired. Check your messages or resend a new code.'**
  String get phoneAddVerifyError;

  /// Debug jump-menu entry for the MFA setup screen
  ///
  /// In en, this message translates to:
  /// **'MFA Setup (TOTP)'**
  String get debugScreenMfaSetup;

  /// Debug jump-menu entry for the MFA login challenge screen
  ///
  /// In en, this message translates to:
  /// **'MFA Challenge'**
  String get debugScreenMfaChallenge;

  /// Debug jump-menu entry for the phone add+verify screen
  ///
  /// In en, this message translates to:
  /// **'Phone Add + Verify'**
  String get debugScreenPhoneAdd;

  /// Title on the biometric lock screen (app re-open, AUTH-11 / UI-SPEC 3.4)
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get biometricLockTitle;

  /// One-line subtitle under the biometric lock title
  ///
  /// In en, this message translates to:
  /// **'Unlock to continue to your account.'**
  String get biometricLockSubtitle;

  /// Primary CTA on the biometric lock screen — triggers the biometric prompt
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get biometricUnlock;

  /// Escape link on the biometric lock screen — signs out and returns to password sign-in (D-40 purge)
  ///
  /// In en, this message translates to:
  /// **'Use password instead'**
  String get signInWithPasswordInstead;

  /// Failure counter shown only when 0 < failCount < 3 (icon + text, not color-only)
  ///
  /// In en, this message translates to:
  /// **'Attempt {count} of 3'**
  String biometricAttemptCounter(int count);

  /// Title on the Vault step-up gate (UI-SPEC 4.1)
  ///
  /// In en, this message translates to:
  /// **'Your Vault'**
  String get vaultLockTitle;

  /// Body copy on the Vault step-up gate explaining the always-locked area
  ///
  /// In en, this message translates to:
  /// **'This area keeps your most sensitive records locked. Unlock to continue.'**
  String get vaultLockBody;

  /// Primary CTA on the Vault step-up gate
  ///
  /// In en, this message translates to:
  /// **'Unlock with biometrics'**
  String get vaultUnlockBiometrics;

  /// Fallback link on the Vault step-up gate (email/SMS code — gated until the SMS gateway lands)
  ///
  /// In en, this message translates to:
  /// **'Use a 6-digit code'**
  String get vaultUseCode;

  /// Headline on the Vault placeholder screen (DF-09 — content lands Phase 3)
  ///
  /// In en, this message translates to:
  /// **'Vault is coming in a later phase.'**
  String get vaultComingSoon;

  /// Detail copy on the Vault placeholder screen
  ///
  /// In en, this message translates to:
  /// **'Secure document storage and your sensitive-records vault will be available once your health record is established.'**
  String get vaultComingSoonDetail;

  /// Forward-looking empty-but-locked note on the Vault gate (Phase 1, no content yet)
  ///
  /// In en, this message translates to:
  /// **'Your Vault is ready. You\'ll be able to add tests, visits, and reports here.'**
  String get vaultReadyNote;

  /// Disabled outlined button on the Vault placeholder (no content yet)
  ///
  /// In en, this message translates to:
  /// **'Learn more'**
  String get learnMore;

  /// Debug jump-menu entry that engages the biometric lock overlay
  ///
  /// In en, this message translates to:
  /// **'Biometric Lock Screen'**
  String get debugScreenBiometricLock;

  /// Debug jump-menu entry for the Vault placeholder screen
  ///
  /// In en, this message translates to:
  /// **'Vault (placeholder)'**
  String get debugScreenVault;

  /// Generic error state shown when an async load fails (P2)
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get commonGenericError;

  /// Status pill text for an enabled/active feature (e.g. 2FA on)
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get statusOn;

  /// Neutral chip on inline-disabled credential-gated rows (DF-08/DF-13)
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get statusComingSoon;

  /// Status chip for an unconfigured integration (custom SMTP)
  ///
  /// In en, this message translates to:
  /// **'Not configured'**
  String get statusNotConfigured;

  /// Status chip for the not-yet-connected SMS gateway (DF-13)
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get statusNotConnected;

  /// App-bar title of the Security Settings screen (UI-SPEC 5.1)
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get securityTitle;

  /// Security Settings section label — 2FA group (UI-SPEC 5.1)
  ///
  /// In en, this message translates to:
  /// **'Two-factor authentication'**
  String get security2faSection;

  /// Security Settings row title — TOTP authenticator-app 2FA
  ///
  /// In en, this message translates to:
  /// **'Authenticator app'**
  String get security2faAuthApp;

  /// Security Settings subtitle when TOTP 2FA is enrolled
  ///
  /// In en, this message translates to:
  /// **'Active — your account is protected with a code'**
  String get security2faActive;

  /// Security Settings subtitle when TOTP 2FA is not enrolled
  ///
  /// In en, this message translates to:
  /// **'Not set up — tap to add an authenticator app'**
  String get security2faNotSetUp;

  /// Security Settings row title — SMS 2FA (inline-disabled, DF-13)
  ///
  /// In en, this message translates to:
  /// **'SMS verification'**
  String get security2faSms;

  /// Security Settings section label — phone group (UI-SPEC 5.1)
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get securityPhoneSection;

  /// Security Settings row title — add/verify a phone number
  ///
  /// In en, this message translates to:
  /// **'Add a phone number'**
  String get securityPhoneAdd;

  /// Security Settings subtitle when phone-add is gated in production (DF-13)
  ///
  /// In en, this message translates to:
  /// **'Phone verification is coming soon'**
  String get securityPhoneComingSoon;

  /// Security Settings section label — biometric group (UI-SPEC 5.1)
  ///
  /// In en, this message translates to:
  /// **'Biometric unlock'**
  String get securityBiometricSection;

  /// Security Settings biometric toggle title (D-52)
  ///
  /// In en, this message translates to:
  /// **'Unlock with biometrics'**
  String get securityBiometricTitle;

  /// Security Settings biometric toggle helper
  ///
  /// In en, this message translates to:
  /// **'Unlock the app with your fingerprint or face.'**
  String get securityBiometricSubtitle;

  /// Security Settings biometric toggle disabled-reason / tooltip
  ///
  /// In en, this message translates to:
  /// **'No biometric hardware detected'**
  String get securityBiometricUnavailable;

  /// Security Settings section label — session group (UI-SPEC 5.1)
  ///
  /// In en, this message translates to:
  /// **'Session security'**
  String get securitySessionSection;

  /// Security Settings session-lock toggle title (D-54)
  ///
  /// In en, this message translates to:
  /// **'Lock when I close the app'**
  String get securitySessionLockTitle;

  /// Security Settings session-lock toggle helper
  ///
  /// In en, this message translates to:
  /// **'Require unlock each time you reopen Wumi Health.'**
  String get securitySessionLockSubtitle;

  /// Security Settings idle-timeout picker label (D-54)
  ///
  /// In en, this message translates to:
  /// **'Lock after inactivity'**
  String get securityIdleTimeoutLabel;

  /// Idle-timeout choice — 5 minutes
  ///
  /// In en, this message translates to:
  /// **'5 min'**
  String get securityTimeout5;

  /// Idle-timeout choice — 15 minutes
  ///
  /// In en, this message translates to:
  /// **'15 min'**
  String get securityTimeout15;

  /// Idle-timeout choice — 30 minutes (default)
  ///
  /// In en, this message translates to:
  /// **'30 min'**
  String get securityTimeout30;

  /// Idle-timeout choice — 60 minutes
  ///
  /// In en, this message translates to:
  /// **'60 min'**
  String get securityTimeout60;

  /// Idle-timeout choice — never auto-lock
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get securityTimeoutNever;

  /// Security Settings section label — Vault unlock method (UI-SPEC 5.1, D-53)
  ///
  /// In en, this message translates to:
  /// **'Vault unlock method'**
  String get securityVaultSection;

  /// Security Settings Vault helper — the lock cannot be disabled (D-53)
  ///
  /// In en, this message translates to:
  /// **'Your Vault is always locked. Choose how you unlock it.'**
  String get securityVaultHelper;

  /// Vault unlock method radio — biometric (preferred, D-52)
  ///
  /// In en, this message translates to:
  /// **'Biometrics'**
  String get securityVaultMethodBiometric;

  /// Vault unlock method radio — email/SMS 6-digit code fallback (D-53)
  ///
  /// In en, this message translates to:
  /// **'6-digit code'**
  String get securityVaultMethodCode;

  /// Security Settings section label — kDebugMode-only developer tools (DF-22)
  ///
  /// In en, this message translates to:
  /// **'Developer'**
  String get securityDeveloperSection;

  /// Security Settings kDebugMode-only row → /debug jump menu (DF-22)
  ///
  /// In en, this message translates to:
  /// **'Debug menu'**
  String get securityDeveloperMenu;

  /// App-bar title of the email-delivery integration screen (DF-08)
  ///
  /// In en, this message translates to:
  /// **'Email delivery'**
  String get emailDeliveryTitle;

  /// Email-delivery screen — current provider row label
  ///
  /// In en, this message translates to:
  /// **'Provider'**
  String get emailDeliveryProviderLabel;

  /// Email-delivery screen — current provider value
  ///
  /// In en, this message translates to:
  /// **'Supabase (default)'**
  String get emailDeliveryProviderValue;

  /// Email-delivery screen — custom SMTP row label
  ///
  /// In en, this message translates to:
  /// **'Custom SMTP'**
  String get emailDeliveryCustomSmtpLabel;

  /// Email-delivery screen — custom SMTP row subtitle
  ///
  /// In en, this message translates to:
  /// **'Send email from your own domain'**
  String get emailDeliveryCustomSmtpValue;

  /// Email-delivery screen — info banner explaining SMTP config (DF-08/D-36)
  ///
  /// In en, this message translates to:
  /// **'Configure custom SMTP in your Supabase project\'s Auth settings to send emails from your own domain.'**
  String get emailDeliveryInfoBanner;

  /// App-bar title of the SMS-gateway integration screen (DF-13)
  ///
  /// In en, this message translates to:
  /// **'SMS gateway'**
  String get smsGatewayTitle;

  /// SMS-gateway screen — status row label
  ///
  /// In en, this message translates to:
  /// **'Gateway status'**
  String get smsGatewayStatusLabel;

  /// SMS-gateway screen — provider configuration help (DF-13/D-29)
  ///
  /// In en, this message translates to:
  /// **'To enable SMS verification, configure Twilio, Vonage, or another SMS provider in your Supabase project\'s Auth settings.'**
  String get smsGatewayConfigHelp;

  /// Splash/onboarding value proposition line (UI-SPEC 1.1)
  ///
  /// In en, this message translates to:
  /// **'One health record, owned by you.'**
  String get splashValueLine;

  /// Splash/onboarding primary CTA → register (UI-SPEC 1.1)
  ///
  /// In en, this message translates to:
  /// **'Get started'**
  String get splashGetStarted;

  /// Splash/onboarding secondary text-button → sign in (UI-SPEC 1.1)
  ///
  /// In en, this message translates to:
  /// **'I already have an account'**
  String get splashHaveAccount;

  /// Debug jump-menu entry for the Security Settings screen
  ///
  /// In en, this message translates to:
  /// **'Security Settings'**
  String get debugScreenSecuritySettings;

  /// Debug jump-menu entry for the email-delivery integration screen
  ///
  /// In en, this message translates to:
  /// **'Email Delivery (DF-08)'**
  String get debugScreenEmailDelivery;

  /// Debug jump-menu entry for the SMS-gateway integration screen
  ///
  /// In en, this message translates to:
  /// **'SMS Gateway (DF-13)'**
  String get debugScreenSmsGateway;

  /// Debug jump-menu entry for the splash/onboarding screen
  ///
  /// In en, this message translates to:
  /// **'Splash / Onboarding'**
  String get debugScreenSplash;

  /// Debug jump-menu entry for the offline/outbox dead-letter surface
  ///
  /// In en, this message translates to:
  /// **'Outbox Dead-letter (A5)'**
  String get debugScreenOutboxDeadLetter;

  /// UI-SPEC §A5 dead-letter heading
  ///
  /// In en, this message translates to:
  /// **'Some changes couldn\'t be saved'**
  String get outboxDeadLetterTitle;

  /// UI-SPEC §A5 dead-letter body copy
  ///
  /// In en, this message translates to:
  /// **'We tried a few times and couldn\'t sync these. Retry, or discard them.'**
  String get outboxDeadLetterBody;

  /// UI-SPEC §A5 / P2 persistent offline banner copy
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — your changes are saved and will sync.'**
  String get outboxOfflineBanner;

  /// UI-SPEC §A5 / P2 pending indicator copy
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 change waiting to sync} other{{count} changes waiting to sync}}'**
  String outboxPendingChangesCount(int count);

  /// UI-SPEC §A5 / P2 all-synced state copy
  ///
  /// In en, this message translates to:
  /// **'All changes synced.'**
  String get outboxAllSynced;

  /// UI-SPEC §A5 per-item Retry button label
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get outboxRetry;

  /// UI-SPEC §A5 per-item Discard button label
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get outboxDiscard;

  /// UI-SPEC §A5 discard confirmation dialog title
  ///
  /// In en, this message translates to:
  /// **'Discard this change?'**
  String get outboxDiscardConfirmTitle;

  /// UI-SPEC §A5 discard confirmation dialog body
  ///
  /// In en, this message translates to:
  /// **'Discard this change? It won\'t be saved.'**
  String get outboxDiscardConfirmBody;

  /// Empty state heading for the A5 dead-letter surface when no items have failed
  ///
  /// In en, this message translates to:
  /// **'Nothing here right now'**
  String get outboxDeadLetterEmpty;

  /// Empty state body for the A5 dead-letter surface when no items have failed
  ///
  /// In en, this message translates to:
  /// **'Changes that fail to sync after several retries will show up here so you can retry or discard them.'**
  String get outboxDeadLetterEmptyBody;

  /// Per-item dead-letter card: how many replay attempts were made before it dead-lettered
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Tried 1 time} other{Tried {count} times}}'**
  String outboxDeadLetterAttempts(int count);

  /// UI-SPEC §A1 identity-capture screen title
  ///
  /// In en, this message translates to:
  /// **'Complete your health profile'**
  String get identityCaptureTitle;

  /// UI-SPEC §A1 identifier-type picker label
  ///
  /// In en, this message translates to:
  /// **'ID type'**
  String get identityIdTypeLabel;

  /// UI-SPEC §A1 identifier-type picker hint
  ///
  /// In en, this message translates to:
  /// **'Choose the ID you have'**
  String get identityIdTypeHint;

  /// UI-SPEC §A1 identifier-type segment: CNIC
  ///
  /// In en, this message translates to:
  /// **'CNIC'**
  String get identityIdTypeCnic;

  /// UI-SPEC §A1 identifier-type segment: B-Form
  ///
  /// In en, this message translates to:
  /// **'B-Form'**
  String get identityIdTypeBform;

  /// UI-SPEC §A1 identifier-type segment: Passport
  ///
  /// In en, this message translates to:
  /// **'Passport'**
  String get identityIdTypePassport;

  /// UI-SPEC §A1 identifier-type segment: None yet
  ///
  /// In en, this message translates to:
  /// **'None yet'**
  String get identityIdTypeNone;

  /// UI-SPEC §A1 CNIC field label
  ///
  /// In en, this message translates to:
  /// **'CNIC'**
  String get identityCnicLabel;

  /// UI-SPEC §A1 CNIC field helper text
  ///
  /// In en, this message translates to:
  /// **'13 digits — shown as XXXXX-XXXXXXX-X.'**
  String get identityCnicHelper;

  /// UI-SPEC §A1 CNIC inline validation error (too short/long)
  ///
  /// In en, this message translates to:
  /// **'CNIC must be 13 digits.'**
  String get identityCnicError;

  /// UI-SPEC §A1 B-Form field label
  ///
  /// In en, this message translates to:
  /// **'B-Form number'**
  String get identityBformLabel;

  /// UI-SPEC §A1 Passport field label
  ///
  /// In en, this message translates to:
  /// **'Passport number'**
  String get identityPassportLabel;

  /// UI-SPEC §A1 calm note shown when 'None yet' is selected
  ///
  /// In en, this message translates to:
  /// **'No ID yet? You can add one later.'**
  String get identityNoneYetNote;

  /// UI-SPEC §A1 given (first) name field label
  ///
  /// In en, this message translates to:
  /// **'Given name'**
  String get identityGivenNameLabel;

  /// UI-SPEC §A1 family (last) name field label
  ///
  /// In en, this message translates to:
  /// **'Family name'**
  String get identityFamilyNameLabel;

  /// UI-SPEC §A1 given/family name inline required-field validation error
  ///
  /// In en, this message translates to:
  /// **'This field is required.'**
  String get identityNameRequiredError;

  /// Shared complete_missing_info_form DoB field label
  ///
  /// In en, this message translates to:
  /// **'Date of birth'**
  String get identityDobLabel;

  /// Shared complete_missing_info_form DoB required validation
  ///
  /// In en, this message translates to:
  /// **'Date of birth is required.'**
  String get identityDobRequired;

  /// Shared complete_missing_info_form gender field label
  ///
  /// In en, this message translates to:
  /// **'Gender'**
  String get identityGenderLabel;

  /// Shared complete_missing_info_form gender required validation
  ///
  /// In en, this message translates to:
  /// **'Gender is required.'**
  String get identityGenderRequired;

  /// Gender option: male
  ///
  /// In en, this message translates to:
  /// **'Male'**
  String get identityGenderMale;

  /// Gender option: female
  ///
  /// In en, this message translates to:
  /// **'Female'**
  String get identityGenderFemale;

  /// Gender option: other
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get identityGenderOther;

  /// Shared complete_missing_info_form phone field label
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get identityPhoneLabel;

  /// Shared complete_missing_info_form phone helper text
  ///
  /// In en, this message translates to:
  /// **'03XX-XXXXXXX'**
  String get identityPhoneHelper;

  /// Shared complete_missing_info_form phone inline validation error
  ///
  /// In en, this message translates to:
  /// **'Enter a valid Pakistani mobile number.'**
  String get identityPhoneError;

  /// UI-SPEC §A1 honest NADRA e-KYC chip label (D2-06) — never 'Verified'
  ///
  /// In en, this message translates to:
  /// **'Verification pending'**
  String get identityEkycChipLabel;

  /// UI-SPEC §A1 honest NADRA e-KYC one-line explainer
  ///
  /// In en, this message translates to:
  /// **'We\'ll verify your CNIC with NADRA once that\'s available — you can continue now.'**
  String get identityEkycExplainer;

  /// UI-SPEC §A1 primary CTA
  ///
  /// In en, this message translates to:
  /// **'Save identity'**
  String get identitySaveCta;

  /// UI-SPEC §A1 save success confirmation
  ///
  /// In en, this message translates to:
  /// **'Identity saved.'**
  String get identitySaveSuccess;

  /// UI-SPEC §A1 generic save error
  ///
  /// In en, this message translates to:
  /// **'Something went wrong saving your identity. Please try again.'**
  String get identitySaveError;

  /// UI-SPEC §A1 duplicate-CNIC error routing toward the A4c claim probe. The routing itself is identityClaimThatRecord — this copy PROMISES an action, so the two must ship together.
  ///
  /// In en, this message translates to:
  /// **'That CNIC is already on file. If this is you, you can claim that record.'**
  String get identityCnicMatchesExisting;

  /// UI-SPEC §A1 → §A4c. The action beside identityCnicMatchesExisting that opens the masked 'Is this your account?' probe. Specified in the Phase-2 UI-SPEC and never built: the error copy shipped promising 'you can claim that record' while nothing navigated, leaving the probe unreachable in production (S11).
  ///
  /// In en, this message translates to:
  /// **'Claim that record'**
  String get identityClaimThatRecord;

  /// UI-SPEC §A1 offline/queued banner (D2-25 identity edits are outbox-eligible)
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — your details are saved and will sync.'**
  String get identityOfflineQueued;

  /// D2-21 reusable dismissible soft-prompt card heading
  ///
  /// In en, this message translates to:
  /// **'Finish setting up your record'**
  String get completeProfilePromptTitle;

  /// D2-21 reusable dismissible soft-prompt card body
  ///
  /// In en, this message translates to:
  /// **'Add your ID and details so your health card and record are ready.'**
  String get completeProfilePromptBody;

  /// D2-21 reusable dismissible soft-prompt dismiss action
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get completeProfilePromptDismiss;

  /// FND-06 debug jump-menu entry label for the identity-capture screen
  ///
  /// In en, this message translates to:
  /// **'Identity Capture (A1)'**
  String get debugScreenIdentityCapture;

  /// FND-06 debug jump-menu entry label for the consent grant/revoke list screen
  ///
  /// In en, this message translates to:
  /// **'Consent List (A3)'**
  String get debugScreenConsentList;

  /// FND-06 debug jump-menu entry label for the A4a forced change-password screen
  ///
  /// In en, this message translates to:
  /// **'Forced Change Password (A4a)'**
  String get debugScreenForcedChangePassword;

  /// FND-06 debug jump-menu entry label for the A4b claim-code redemption screen
  ///
  /// In en, this message translates to:
  /// **'Claim Redeem (A4b)'**
  String get debugScreenClaimRedeem;

  /// FND-06 debug jump-menu entry label for the A4c masked-probe / A4d already-claimed screen
  ///
  /// In en, this message translates to:
  /// **'Claim Probe (A4c/A4d)'**
  String get debugScreenClaimProbe;

  /// UI-SPEC §A3 screen title
  ///
  /// In en, this message translates to:
  /// **'Who can see your record'**
  String get consentListTitle;

  /// UI-SPEC §A3 grouped-by-status section header
  ///
  /// In en, this message translates to:
  /// **'Pending requests'**
  String get consentSectionPending;

  /// UI-SPEC §A3 grouped-by-status section header
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get consentSectionActive;

  /// UI-SPEC §A3 grouped-by-status section header
  ///
  /// In en, this message translates to:
  /// **'Revoked & expired'**
  String get consentSectionRevoked;

  /// UI-SPEC §A3 empty-state heading
  ///
  /// In en, this message translates to:
  /// **'You haven\'t shared your record yet'**
  String get consentEmptyTitle;

  /// UI-SPEC §A3 empty-state body
  ///
  /// In en, this message translates to:
  /// **'Grant a doctor or facility access when you\'re ready — you stay in control and can revoke anytime.'**
  String get consentEmptyBody;

  /// UI-SPEC §A3 primary CTA (empty state + grant-flow confirm)
  ///
  /// In en, this message translates to:
  /// **'Grant access'**
  String get consentGrantCta;

  /// UI-SPEC §A3 status pill text — active grant
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get consentStatusActive;

  /// UI-SPEC §A3 status pill text — pending/proposed grant
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get consentStatusPending;

  /// UI-SPEC §A3 status pill text — revoked/expired grant
  ///
  /// In en, this message translates to:
  /// **'Revoked'**
  String get consentStatusRevoked;

  /// UI-SPEC §A3 scope chip — whole-record grant
  ///
  /// In en, this message translates to:
  /// **'Whole record'**
  String get consentScopeWhole;

  /// UI-SPEC §A3 scope chip — labs category
  ///
  /// In en, this message translates to:
  /// **'Lab results'**
  String get consentCategoryLabs;

  /// UI-SPEC §A3 scope chip — prescriptions category
  ///
  /// In en, this message translates to:
  /// **'Prescriptions'**
  String get consentCategoryPrescriptions;

  /// UI-SPEC §A3 scope chip — encounters category
  ///
  /// In en, this message translates to:
  /// **'Visits'**
  String get consentCategoryEncounters;

  /// UI-SPEC §A3 scope chip — imaging category
  ///
  /// In en, this message translates to:
  /// **'Imaging'**
  String get consentCategoryImaging;

  /// UI-SPEC §A3 per-grant revoke action
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get consentRevokeCta;

  /// UI-SPEC §A3 revoke destructive-confirm title
  ///
  /// In en, this message translates to:
  /// **'Revoke access for {target}?'**
  String consentRevokeConfirmTitle(String target);

  /// UI-SPEC §A3 revoke destructive-confirm body
  ///
  /// In en, this message translates to:
  /// **'They\'ll lose access immediately.'**
  String get consentRevokeConfirmBody;

  /// UI-SPEC §A3 revoke success confirmation
  ///
  /// In en, this message translates to:
  /// **'Access revoked. {target} can no longer view your record.'**
  String consentRevokeSuccess(String target);

  /// UI-SPEC §A3 generic grant/revoke/approve/deny error
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get consentActionError;

  /// UI-SPEC §A3 offline/queued banner (D2-25 grant/revoke are outbox-eligible)
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — this change is saved and will apply when you reconnect.'**
  String get consentOfflineQueued;

  /// UI-SPEC §A3 provider access-request row label
  ///
  /// In en, this message translates to:
  /// **'{provider} is requesting access to your {scope}.'**
  String consentProviderRequestLabel(String provider, String scope);

  /// UI-SPEC §A3 provider-request approve action
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get consentApproveCta;

  /// UI-SPEC §A3 provider-request deny action
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get consentDenyCta;

  /// UI-SPEC §A3 audit-reassurance footer line (the history VIEW itself is Phase 3 / P7 — not built here)
  ///
  /// In en, this message translates to:
  /// **'Every change here is recorded in your access history.'**
  String get consentAuditFooter;

  /// UI-SPEC §A3 grant-flow step 1 header
  ///
  /// In en, this message translates to:
  /// **'Who are you sharing with?'**
  String get consentGrantFlowTargetStep;

  /// UI-SPEC §A3 grant-flow step 2 header
  ///
  /// In en, this message translates to:
  /// **'What can they see?'**
  String get consentGrantFlowScopeStep;

  /// UI-SPEC §A3 grant-flow step 3 header
  ///
  /// In en, this message translates to:
  /// **'Until when? (optional)'**
  String get consentGrantFlowExpiryStep;

  /// UI-SPEC §A3 grant-flow step 3 date-picker button placeholder (before a date is chosen)
  ///
  /// In en, this message translates to:
  /// **'Choose an expiry date'**
  String get consentGrantFlowExpiryPicker;

  /// UI-SPEC §A3 grant-flow step 4 header — re-displays the resolved selection before the terminal action (T-02-64)
  ///
  /// In en, this message translates to:
  /// **'Review and confirm'**
  String get consentGrantFlowConfirmStep;

  /// Locked Variant A target step — provider segment of the segmented toggle
  ///
  /// In en, this message translates to:
  /// **'Doctor & staff'**
  String get consentGrantSegmentProviders;

  /// Locked Variant A target step — facility segment of the segmented toggle
  ///
  /// In en, this message translates to:
  /// **'Facility'**
  String get consentGrantSegmentFacilities;

  /// Locked Variant A target step — the debounced directory-search field label
  ///
  /// In en, this message translates to:
  /// **'Search by name'**
  String get consentGranteeSearchLabel;

  /// Locked Variant A target step — provider-search min-chars helper (locked copy)
  ///
  /// In en, this message translates to:
  /// **'Type at least 3 letters of their name.'**
  String get consentGranteeSearchMinCharsHelper;

  /// Variant A target step — facility-filter helper (facility queries need only be non-empty)
  ///
  /// In en, this message translates to:
  /// **'Type a facility name.'**
  String get consentGranteeSearchFacilityHelper;

  /// Locked Variant A target step — empty-results state (locked copy)
  ///
  /// In en, this message translates to:
  /// **'No one found — check the spelling.'**
  String get consentGranteeSearchEmpty;

  /// Locked Variant A target step — calm inline cooldown message for the server rate_limited signal (120/rolling-hour cap)
  ///
  /// In en, this message translates to:
  /// **'You\'ve searched a lot just now. Wait a moment, then try again.'**
  String get consentGranteeSearchRateLimited;

  /// Variant A target step — search error-state retry action (P2 problem+fix)
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get consentGranteeSearchRetry;

  /// Accessibility label announced for the currently-selected grantee result row
  ///
  /// In en, this message translates to:
  /// **'Selected: {name}'**
  String consentGranteeSelectedSemantics(String name);

  /// Grant-flow scope step — the category-scope radio option (expands the single-select category radios, IN-04)
  ///
  /// In en, this message translates to:
  /// **'One category'**
  String get consentScopeCategoryOption;

  /// Grant-flow step-advance CTA (52 dp; selection/scope-gated)
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get consentGrantContinue;

  /// Grant-flow step-back affordance tooltip
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get consentGrantBack;

  /// Grant-flow expiry step — the explicit no-expiry default (skippable step, null expiry)
  ///
  /// In en, this message translates to:
  /// **'No expiry'**
  String get consentGrantNoExpiry;

  /// Grant-flow expiry step — semantics/tooltip for the clear-expiry affordance (returns to no expiry)
  ///
  /// In en, this message translates to:
  /// **'Clear expiry date'**
  String get consentGrantClearExpiry;

  /// Grant-flow confirm step — label for the resolved grantee row
  ///
  /// In en, this message translates to:
  /// **'Sharing with'**
  String get consentGrantConfirmTarget;

  /// Grant-flow confirm step — label for the chosen scope row
  ///
  /// In en, this message translates to:
  /// **'They can see'**
  String get consentGrantConfirmScope;

  /// Grant-flow confirm step — label for the expiry row
  ///
  /// In en, this message translates to:
  /// **'Until'**
  String get consentGrantConfirmExpiry;

  /// Localized facility-type sublabel (facilities.type token 'hospital')
  ///
  /// In en, this message translates to:
  /// **'Hospital'**
  String get facilityTypeHospital;

  /// Localized facility-type sublabel (facilities.type token 'clinic')
  ///
  /// In en, this message translates to:
  /// **'Clinic'**
  String get facilityTypeClinic;

  /// Localized facility-type sublabel (facilities.type token 'lab')
  ///
  /// In en, this message translates to:
  /// **'Lab'**
  String get facilityTypeLab;

  /// Localized facility-type sublabel (facilities.type token 'pharmacy')
  ///
  /// In en, this message translates to:
  /// **'Pharmacy'**
  String get facilityTypePharmacy;

  /// Neutral fallback grantee label when the server could not resolve a display name
  ///
  /// In en, this message translates to:
  /// **'A provider'**
  String get consentUnnamedGrantee;

  /// UI-SPEC §A4a forced change-password title (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Set your password'**
  String get claimA4aTitle;

  /// UI-SPEC §A4a forced change-password body (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Your clinic created your record. Choose a password to finish setting up your account.'**
  String get claimA4aBody;

  /// UI-SPEC §A4a forced change-password CTA (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Set password and continue'**
  String get claimA4aCta;

  /// UI-SPEC §A4a expired-temp-password error (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'This temporary password has expired — ask your clinic to reissue it.'**
  String get claimA4aExpiredError;

  /// UI-SPEC §A4b claim-code redemption title (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Claim your health record'**
  String get claimA4bTitle;

  /// UI-SPEC §A4b/A4c claim-code field label (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Claim code'**
  String get claimCodeLabel;

  /// UI-SPEC §A4b claim-code helper text (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'On the slip from your clinic.'**
  String get claimCodeHelper;

  /// UI-SPEC §A4b complete-your-details step header
  ///
  /// In en, this message translates to:
  /// **'Complete your details'**
  String get claimCompleteDetailsTitle;

  /// UI-SPEC §A4b primary CTA (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Claim and continue'**
  String get claimA4bCta;

  /// UI-SPEC §A4b invalid-code error (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'That claim code isn\'t valid or has expired. Check the slip or ask your clinic.'**
  String get claimInvalidCodeError;

  /// UI-SPEC §A4b success confirmation (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Your record is now linked to your account.'**
  String get claimA4bSuccess;

  /// UI-SPEC §A4c masked-probe title (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Is this your account?'**
  String get claimA4cTitle;

  /// UI-SPEC §A4c masked-probe body (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'We found an existing record that may be yours. Confirm with the code your clinic gave you.'**
  String get claimA4cBody;

  /// UI-SPEC §A4c match-confirm affordance (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Yes, this is me'**
  String get claimA4cYesThisIsMe;

  /// UI-SPEC §A4c match-decline affordance (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'No, not mine'**
  String get claimA4cNotMine;

  /// UI-SPEC §A4c code-entry field label after match confirm (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Enter your claim code'**
  String get claimA4cEnterCode;

  /// UI-SPEC §A4c primary CTA (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Claim my record'**
  String get claimA4cCta;

  /// UI-SPEC §A4c first-wrong-code inline error (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'That code didn\'t match. Try again.'**
  String get claimWrongOnceError;

  /// UI-SPEC §A4c ADMIN-REVIEW terminal heading
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t verify this'**
  String get claimAdminReviewTitle;

  /// UI-SPEC §A4c ADMIN-REVIEW terminal body (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'For your security, this needs an admin review before it can be linked — we\'ve flagged it.'**
  String get claimAdminReviewBody;

  /// UI-SPEC §A4c rate-limited inline message (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Please wait {seconds}s before trying again.'**
  String claimRateLimited(int seconds);

  /// UI-SPEC §A4d locked DF-29 copy (verbatim, reused from authEmailAlreadyRegistered's wording)
  ///
  /// In en, this message translates to:
  /// **'This email is already registered.'**
  String get claimAlreadyRegistered;

  /// UI-SPEC §A4d log-in-instead link (verbatim, locked)
  ///
  /// In en, this message translates to:
  /// **'Log in instead'**
  String get claimLogInInstead;

  /// UI-SPEC §A4d reset-password affordance
  ///
  /// In en, this message translates to:
  /// **'Reset password'**
  String get claimResetPassword;

  /// Screen-reader suffix announcing a masked field on the A4c probe match card
  ///
  /// In en, this message translates to:
  /// **'masked'**
  String get claimMaskedAnnounce;

  /// Generic claim-flow error fallback
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get claimGenericError;

  /// UI-SPEC M6 offline state for the online-only claim flow
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — try again when connected.'**
  String get claimOfflineError;

  /// The complete-missing-info step's CTA within the claim flow
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get claimCompleteCta;

  /// Link on the A4c entry offering the CNIC-probe path
  ///
  /// In en, this message translates to:
  /// **'Don\'t have a claim code?'**
  String get claimNoAccountYet;

  /// Unfinalized record when the server supplied no resource status
  ///
  /// In en, this message translates to:
  /// **'Provisional'**
  String get timelineProvisional;

  /// Visible and spoken label for an unfinalized resource and its current lifecycle status
  ///
  /// In en, this message translates to:
  /// **'Provisional · {status}'**
  String timelineProvisionalStatus(String status);

  /// App-bar title of the Records-tab medical timeline (PAT-01)
  ///
  /// In en, this message translates to:
  /// **'Records'**
  String get timelineTitle;

  /// Primary CTA on the timeline — opens the self-report add sheet (UI-SPEC §2)
  ///
  /// In en, this message translates to:
  /// **'Add a record'**
  String get timelineAddRecordCta;

  /// Timeline empty-state heading (UI-SPEC §2 Copywriting Contract, verbatim)
  ///
  /// In en, this message translates to:
  /// **'Your health record starts here'**
  String get timelineEmptyTitle;

  /// Timeline empty-state body (UI-SPEC §2 Copywriting Contract, verbatim)
  ///
  /// In en, this message translates to:
  /// **'When you visit a clinic, get a test, or add your own note, it appears on this timeline. Nothing has been added yet.'**
  String get timelineEmptyBody;

  /// Timeline generic load error (UI-SPEC error-state contract) — paired with a Retry button
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this timeline. Check your connection and tap Retry.'**
  String get timelineLoadError;

  /// Retry button on the timeline error state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get timelineRetry;

  /// Timeline offline banner (UI-SPEC §2 P2 offline copy, verbatim)
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — your card, profile and recent timeline are shown from your last visit. New results and reports need a connection.'**
  String get timelineOfflineBanner;

  /// Accessibility label for the layout segmented control
  ///
  /// In en, this message translates to:
  /// **'Layout'**
  String get timelineLayoutLabel;

  /// Label for the unified reverse-chronological layout
  ///
  /// In en, this message translates to:
  /// **'Timeline'**
  String get timelineLayoutUnified;

  /// Label for the grouped-by-visit layout (default)
  ///
  /// In en, this message translates to:
  /// **'By visit'**
  String get timelineLayoutGrouped;

  /// Label for the sectioned-by-type layout
  ///
  /// In en, this message translates to:
  /// **'By type'**
  String get timelineLayoutSectioned;

  /// Heading/label for the filter bar
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get timelineFiltersLabel;

  /// Date-range filter chip label
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get timelineFilterDate;

  /// Facility filter chip label
  ///
  /// In en, this message translates to:
  /// **'Facility'**
  String get timelineFilterFacility;

  /// Action that removes all active timeline filters
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get timelineClearFilters;

  /// Timeline type filter / section label — encounters
  ///
  /// In en, this message translates to:
  /// **'Visits'**
  String get timelineTypeEncounter;

  /// Timeline type filter / section label — diagnostic reports
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get timelineTypeReport;

  /// Timeline type filter / section label — medication requests
  ///
  /// In en, this message translates to:
  /// **'Prescriptions'**
  String get timelineTypePrescription;

  /// Timeline type filter / section label — observations
  ///
  /// In en, this message translates to:
  /// **'Vitals'**
  String get timelineTypeVital;

  /// Timeline type filter / section label — patient self-reported
  ///
  /// In en, this message translates to:
  /// **'Added by you'**
  String get timelineTypeSelfReported;

  /// Badge on a patient-authored timeline row (UI-SPEC §2, verbatim)
  ///
  /// In en, this message translates to:
  /// **'Added by you · self-reported'**
  String get timelineSelfAuthoredBadge;

  /// Masked title of a Vault-locked timeline placeholder row (UI-SPEC §2 / D3-07)
  ///
  /// In en, this message translates to:
  /// **'Protected record'**
  String get timelineVaultLockedTitle;

  /// Sub-label of a Vault-locked timeline placeholder row
  ///
  /// In en, this message translates to:
  /// **'Locked · tap to unlock'**
  String get timelineVaultLockedHint;

  /// Tag on a revealed (unlocked) vault record so the owner knows it is still protected (founder per-item model)
  ///
  /// In en, this message translates to:
  /// **'Vault item'**
  String get timelineVaultItemBadge;

  /// Formatted occurred-at date for a timeline row
  ///
  /// In en, this message translates to:
  /// **'{date}'**
  String timelineOccurredOn(String date);

  /// Fallback when a timeline row has no occurred-at timestamp
  ///
  /// In en, this message translates to:
  /// **'No date'**
  String get timelineNoDate;

  /// Facility label when a timeline row / visit has no facility id
  ///
  /// In en, this message translates to:
  /// **'No facility recorded'**
  String get timelineUnknownFacility;

  /// Neutral facility label shown when a facility id is present but a facility-name lookup does not exist yet (the timeline RPC returns only facility_id; name resolution is a later plan). Never renders a raw UUID (ENGINEERING.md §2 — no misleading data).
  ///
  /// In en, this message translates to:
  /// **'Care facility'**
  String get timelineFacilityGeneric;

  /// Section label for the decrypted narrative in the detail sheet
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get timelineDetailNarrativeLabel;

  /// Detail-sheet body when a timeline row has no narrative
  ///
  /// In en, this message translates to:
  /// **'No additional notes were recorded for this entry.'**
  String get timelineDetailNoNarrative;

  /// Close action on the timeline detail sheet
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get timelineDetailClose;

  /// PAT-05 inline block shown on a provider-authored row's detail (UI-SPEC §2 integrity copy)
  ///
  /// In en, this message translates to:
  /// **'This was recorded by your provider. Only they can change it. You can add your own note about it instead.'**
  String get timelinePat05Block;

  /// Destructive-confirm title for deleting a self-authored record (UI-SPEC §2, verbatim)
  ///
  /// In en, this message translates to:
  /// **'Delete this note?'**
  String get timelineDeleteConfirmTitle;

  /// Destructive-confirm body for deleting a self-authored record (UI-SPEC §2)
  ///
  /// In en, this message translates to:
  /// **'This removes the record you added. Records added by a provider can\'t be deleted. This can\'t be undone.'**
  String get timelineDeleteConfirmBody;

  /// Destructive-confirm action label for deleting a self-authored record
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get timelineDeleteConfirmAction;

  /// Delete affordance on a self-authored row's detail sheet
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get timelineDeleteSelfAuthoredCta;

  /// Title of the self-report add sheet
  ///
  /// In en, this message translates to:
  /// **'Add a record'**
  String get timelineAddSheetTitle;

  /// Label above the visit-attachment choice in the add sheet
  ///
  /// In en, this message translates to:
  /// **'Attach this note to'**
  String get timelineAddSheetAttachLabel;

  /// Add-sheet attachment option — start a new patient-created visit
  ///
  /// In en, this message translates to:
  /// **'A new visit'**
  String get timelineAddSheetNewVisit;

  /// Add-sheet attachment option — a standalone note with no visit
  ///
  /// In en, this message translates to:
  /// **'No visit'**
  String get timelineAddSheetNoVisit;

  /// Add-sheet attachment option — an existing patient-created visit (never an app/hospital visit)
  ///
  /// In en, this message translates to:
  /// **'A visit you added'**
  String get timelineAddSheetExistingVisit;

  /// Text-field label for the self-report note
  ///
  /// In en, this message translates to:
  /// **'Your note'**
  String get timelineAddSheetNoteLabel;

  /// Text-field helper for the self-report note
  ///
  /// In en, this message translates to:
  /// **'Describe what you\'d like to add to your record.'**
  String get timelineAddSheetNoteHint;

  /// Primary action on the self-report add sheet
  ///
  /// In en, this message translates to:
  /// **'Save note'**
  String get timelineAddSheetSave;

  /// Honest Phase-4 seam message: patient authoring of the four clinician-authored timeline tables lands in a later phase (ENGINEERING.md §2 — no fake writes)
  ///
  /// In en, this message translates to:
  /// **'Adding your own visits and notes to your record is coming in a later update — provider-recorded entries appear here automatically today.'**
  String get timelineAddSheetComingSoon;

  /// Debug jump-menu label for the real Records-tab timeline
  ///
  /// In en, this message translates to:
  /// **'Patient · Records timeline'**
  String get debugScreenTimeline;

  /// App-bar title of the patient-reported medical-info screen (PAT-02, UI-SPEC §6)
  ///
  /// In en, this message translates to:
  /// **'Medical info'**
  String get medicalInfoTitle;

  /// Header of the read-only clinician-recorded layer (UI-SPEC §6, verbatim)
  ///
  /// In en, this message translates to:
  /// **'Recorded by your provider'**
  String get medicalInfoProviderLayerTitle;

  /// Header of the editable patient-asserted layer (UI-SPEC §6, verbatim)
  ///
  /// In en, this message translates to:
  /// **'Added by you'**
  String get medicalInfoAddedByYouLayerTitle;

  /// Empty state for the provider-recorded layer (UI-SPEC §6 Copywriting Contract, verbatim)
  ///
  /// In en, this message translates to:
  /// **'No allergies or conditions recorded by a provider yet.'**
  String get medicalInfoProviderEmpty;

  /// Empty state for the added-by-you layer (UI-SPEC §6 Copywriting Contract, verbatim)
  ///
  /// In en, this message translates to:
  /// **'You haven\'t added anything yet — tap Add.'**
  String get medicalInfoAddedByYouEmpty;

  /// Generic load error for the medical-info screen (UI-SPEC error-state contract) — paired with Retry
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your medical info. Check your connection and tap Retry.'**
  String get medicalInfoLoadError;

  /// Retry button on the medical-info error state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get medicalInfoRetry;

  /// Success confirmation after a medical-info add/edit (UI-SPEC §6, verbatim)
  ///
  /// In en, this message translates to:
  /// **'Saved.'**
  String get medicalInfoSaved;

  /// Confirmation when a medical-info edit is queued to the outbox while offline (UI-SPEC, verbatim)
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — your change is saved and will sync when you\'re back online.'**
  String get medicalInfoQueuedOffline;

  /// CTA to add a self-reported allergy (UI-SPEC §6)
  ///
  /// In en, this message translates to:
  /// **'Add allergy'**
  String get medicalInfoAddAllergyCta;

  /// CTA to add a self-reported condition (UI-SPEC §6)
  ///
  /// In en, this message translates to:
  /// **'Add condition'**
  String get medicalInfoAddConditionCta;

  /// CTA to set the patient's blood group as an asserted fact (UI-SPEC §6)
  ///
  /// In en, this message translates to:
  /// **'Set blood group'**
  String get medicalInfoSetBloodGroupCta;

  /// Badge/label on a provider-recorded fact row, with a drill-in chevron to provenance (UI-SPEC §6)
  ///
  /// In en, this message translates to:
  /// **'Recorded by your provider'**
  String get medicalInfoProviderBadge;

  /// Badge on a patient-asserted fact row (UI-SPEC §6, matches the timeline self-authored badge)
  ///
  /// In en, this message translates to:
  /// **'Added by you · self-reported'**
  String get medicalInfoSelfBadge;

  /// Title of the provider-fact provenance drill-down sheet (UI-SPEC §6 / D3-16)
  ///
  /// In en, this message translates to:
  /// **'Where this came from'**
  String get medicalInfoProvenanceTitle;

  /// Label for the recorder name/role in the provenance drill-down
  ///
  /// In en, this message translates to:
  /// **'Recorded by'**
  String get medicalInfoProvenanceRecordedBy;

  /// Label for the facility in the provenance drill-down
  ///
  /// In en, this message translates to:
  /// **'At'**
  String get medicalInfoProvenanceFacility;

  /// Label for the linked source visit date in the provenance drill-down
  ///
  /// In en, this message translates to:
  /// **'During your visit on'**
  String get medicalInfoProvenanceVisit;

  /// Neutral fallback when a provider fact's recorder name could not be resolved
  ///
  /// In en, this message translates to:
  /// **'A provider'**
  String get medicalInfoProvenanceUnknownRecorder;

  /// Shown in the provenance drill-down when a provider fact was not attached to a visit
  ///
  /// In en, this message translates to:
  /// **'Not linked to a specific visit'**
  String get medicalInfoProvenanceNoVisit;

  /// PAT-05 edit-block copy shown when a patient tries to edit a provider fact (UI-SPEC §6 Copywriting Contract, verbatim shape)
  ///
  /// In en, this message translates to:
  /// **'This was recorded by {recorder} at {facility} on {date}. Only they can change it. You can add your own note about it instead.'**
  String medicalInfoPat05Block(String recorder, String facility, String date);

  /// Section label for the decrypted note on a fact detail
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get medicalInfoNotesLabel;

  /// Shown when a fact has no note
  ///
  /// In en, this message translates to:
  /// **'No note was recorded.'**
  String get medicalInfoNoNote;

  /// Destructive-confirm title for deleting a self-added fact (UI-SPEC §6 Copywriting Contract, verbatim)
  ///
  /// In en, this message translates to:
  /// **'Delete this note?'**
  String get medicalInfoDeleteConfirmTitle;

  /// Destructive-confirm body for deleting a self-added fact (UI-SPEC §6 Copywriting Contract, verbatim shape)
  ///
  /// In en, this message translates to:
  /// **'This removes the record you added ({label}). Records added by a provider can\'t be deleted. This can\'t be undone.'**
  String medicalInfoDeleteConfirmBody(String label);

  /// Destructive-confirm action label for deleting a self-added fact
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get medicalInfoDeleteConfirmAction;

  /// Delete affordance on a self-added fact detail
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get medicalInfoDeleteCta;

  /// Edit affordance on a self-added fact detail
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get medicalInfoEditCta;

  /// Title of the add-allergy sheet
  ///
  /// In en, this message translates to:
  /// **'Add allergy'**
  String get medicalInfoAddAllergyTitle;

  /// Title of the add-condition sheet
  ///
  /// In en, this message translates to:
  /// **'Add condition'**
  String get medicalInfoAddConditionTitle;

  /// Title of the set-blood-group sheet
  ///
  /// In en, this message translates to:
  /// **'Set blood group'**
  String get medicalInfoSetBloodGroupTitle;

  /// Title of the edit sheet for a self-added fact
  ///
  /// In en, this message translates to:
  /// **'Edit this note'**
  String get medicalInfoEditFactTitle;

  /// Search-field placeholder for the allergy catalog (UI-SPEC §6, verbatim)
  ///
  /// In en, this message translates to:
  /// **'Search allergies…'**
  String get medicalInfoSearchAllergyHint;

  /// Search-field placeholder for the condition catalog
  ///
  /// In en, this message translates to:
  /// **'Search conditions…'**
  String get medicalInfoSearchConditionHint;

  /// Visible label above the coded-catalog search field (not placeholder-only, a11y)
  ///
  /// In en, this message translates to:
  /// **'Find it in the list'**
  String get medicalInfoSearchLabel;

  /// Hint shown before the search query reaches the minimum length
  ///
  /// In en, this message translates to:
  /// **'Keep typing to search…'**
  String get medicalInfoSearchTypeMore;

  /// Shown when a catalog search returns nothing — points at the other/not-listed free-note
  ///
  /// In en, this message translates to:
  /// **'No matches. Add it as a note below.'**
  String get medicalInfoSearchNoResults;

  /// The other/not-listed affordance that captures a free-text note (UI-SPEC §6, verbatim)
  ///
  /// In en, this message translates to:
  /// **'Can\'t find it? Add it as a note'**
  String get medicalInfoOtherNotListed;

  /// Text-field label for the other/not-listed free note
  ///
  /// In en, this message translates to:
  /// **'Describe it'**
  String get medicalInfoFreeNoteLabel;

  /// Text-field helper for the other/not-listed free note
  ///
  /// In en, this message translates to:
  /// **'e.g. a specific medicine or food not in the list'**
  String get medicalInfoFreeNoteHint;

  /// Optional free-text note alongside a coded pick
  ///
  /// In en, this message translates to:
  /// **'Add a note (optional)'**
  String get medicalInfoNoteOptionalLabel;

  /// Label for the clinical-status selector in the add/edit sheet
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get medicalInfoClinicalStatusLabel;

  /// Clinical-status option — active
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get medicalInfoStatusActive;

  /// Clinical-status option — inactive
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get medicalInfoStatusInactive;

  /// Clinical-status option — resolved
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get medicalInfoStatusResolved;

  /// Label showing the currently-picked catalog item in the add sheet
  ///
  /// In en, this message translates to:
  /// **'Selected'**
  String get medicalInfoSelectedLabel;

  /// Label for the blood-group value field
  ///
  /// In en, this message translates to:
  /// **'Blood group'**
  String get medicalInfoBloodGroupLabel;

  /// Helper for the blood-group value field
  ///
  /// In en, this message translates to:
  /// **'e.g. O+, A−, B+, AB−'**
  String get medicalInfoBloodGroupHint;

  /// Primary save action on the add/edit sheet
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get medicalInfoSaveCta;

  /// Generic write-failure message for a medical-info add/edit/delete (no codes/jargon)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save this right now. Please try again in a moment.'**
  String get medicalInfoSaveError;

  /// Cancel action on the add/edit sheet and destructive confirm
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get medicalInfoCancelCta;

  /// Close action on a fact detail sheet
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get medicalInfoDetailClose;

  /// Validation shown when neither a catalog pick nor a free note was provided
  ///
  /// In en, this message translates to:
  /// **'Pick an item from the list, or add it as a note.'**
  String get medicalInfoValidationEmpty;

  /// Neutral fallback date used in the PAT-05 block when a provider fact has no recorded date
  ///
  /// In en, this message translates to:
  /// **'an earlier date'**
  String get medicalInfoUnknownDate;

  /// Neutral fallback facility used in the PAT-05 block when a provider fact has no linked facility
  ///
  /// In en, this message translates to:
  /// **'their facility'**
  String get medicalInfoUnknownFacility;

  /// Debug jump-menu label for the patient-reported medical-info screen
  ///
  /// In en, this message translates to:
  /// **'Patient · Medical info'**
  String get debugScreenMedicalInfo;

  /// App-bar title of the patient trends hub (UI-SPEC §4)
  ///
  /// In en, this message translates to:
  /// **'Your vitals & trends'**
  String get trendsTitle;

  /// Heading above the vitals grid on the trends hub
  ///
  /// In en, this message translates to:
  /// **'Your vitals'**
  String get trendsVitalsHeading;

  /// Heading of the trends insufficient-data state
  ///
  /// In en, this message translates to:
  /// **'No trends to show yet'**
  String get trendsEmptyTitle;

  /// Body of the trends insufficient-data state (UI-SPEC §4, verbatim)
  ///
  /// In en, this message translates to:
  /// **'Need at least 2 readings to show a trend. As your vitals and results build up, graphs appear here.'**
  String get trendsEmptyBody;

  /// Error state when the trends grid fails to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your trends. Check your connection and tap Retry.'**
  String get trendsLoadError;

  /// Error surfaced when a single metric's detail series fails to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this trend right now. Please try again in a moment.'**
  String get trendsSeriesError;

  /// Calm one-line hint on Home / trends when offline (online-first, D3-34)
  ///
  /// In en, this message translates to:
  /// **'Trends need a connection to load.'**
  String get trendsOfflineHint;

  /// Retry button on the trends error states
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get trendsRetry;

  /// Status chip on a vitals card whose latest reading is outside the normal band
  ///
  /// In en, this message translates to:
  /// **'Out of range'**
  String get trendsOutOfRange;

  /// Accessible label for the 1W/1M/3M/1Y range control
  ///
  /// In en, this message translates to:
  /// **'Time range'**
  String get trendsRangeLabel;

  /// Range control — last week
  ///
  /// In en, this message translates to:
  /// **'1W'**
  String get trendsRangeWeek;

  /// Range control — last month
  ///
  /// In en, this message translates to:
  /// **'1M'**
  String get trendsRangeMonth;

  /// Range control — last three months
  ///
  /// In en, this message translates to:
  /// **'3M'**
  String get trendsRangeThreeMonths;

  /// Range control — last year
  ///
  /// In en, this message translates to:
  /// **'1Y'**
  String get trendsRangeYear;

  /// Label of the low-value stat on the trend detail
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get trendsStatLow;

  /// Label of the average-value stat on the trend detail
  ///
  /// In en, this message translates to:
  /// **'Average'**
  String get trendsStatAvg;

  /// Label of the high-value stat on the trend detail
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get trendsStatHigh;

  /// Heading of the readings list on the trend detail
  ///
  /// In en, this message translates to:
  /// **'Readings'**
  String get trendsReadingsHeading;

  /// Neutral fallback when a reading has no recorded date
  ///
  /// In en, this message translates to:
  /// **'Date not recorded'**
  String get trendsNoDate;

  /// How many readings back a vitals-grid metric
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 reading} other{{count} readings}}'**
  String trendsReadingCount(int count);

  /// Heading of the Home 'Your trends' featured-sparkline section
  ///
  /// In en, this message translates to:
  /// **'Your trends'**
  String get homeTrendsHeading;

  /// Action linking from the Home trends section to the full trends hub
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get homeTrendsSeeAll;

  /// Debug jump-menu label for the patient trends hub
  ///
  /// In en, this message translates to:
  /// **'Patient · Trends hub'**
  String get debugScreenTrends;

  /// Debug jump-menu label for a per-metric trend detail deep-link
  ///
  /// In en, this message translates to:
  /// **'Patient · Trend detail (HR)'**
  String get debugScreenTrendDetail;

  /// App-bar title of the patient Reports list (UI-SPEC §3)
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get reportsTitle;

  /// Reports list empty state (UI-SPEC §3 Copywriting Contract, verbatim)
  ///
  /// In en, this message translates to:
  /// **'No reports yet — they\'ll appear here once a lab or clinic publishes one for you.'**
  String get reportsEmptyBody;

  /// Reports list generic load-error copy
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your reports. Check your connection and tap Retry.'**
  String get reportsLoadError;

  /// Retry button on the reports load-error state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get reportsRetry;

  /// Report-open error copy (UI-SPEC §3, verbatim) — expired signed URL / open failure
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this file. The link may have expired — pull to refresh, then try again.'**
  String get reportsOpenError;

  /// Primary per-file action: open the report in the OS viewer
  ///
  /// In en, this message translates to:
  /// **'Open report'**
  String get reportsOpen;

  /// Per-file action: save a persistent offline copy
  ///
  /// In en, this message translates to:
  /// **'Download for offline'**
  String get reportsDownloadOffline;

  /// Confirmation after downloading a report for offline
  ///
  /// In en, this message translates to:
  /// **'Saved for offline. It\'ll open without a connection.'**
  String get reportsDownloadedForOffline;

  /// Header action: export a record-summary PDF (DF-42)
  ///
  /// In en, this message translates to:
  /// **'Export summary'**
  String get reportsExportSummary;

  /// Header/health-card action: export the health-card PDF (DF-42)
  ///
  /// In en, this message translates to:
  /// **'Save card as PDF'**
  String get reportsSaveCardPdf;

  /// Tooltip for the reports export overflow menu
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get reportsExportTooltip;

  /// Tooltip for a report row's overflow menu
  ///
  /// In en, this message translates to:
  /// **'Report actions'**
  String get reportsRowActionsTooltip;

  /// Fallback title for a report row with no title
  ///
  /// In en, this message translates to:
  /// **'Untitled report'**
  String get reportsUntitled;

  /// Neutral source label for a report (the RPC returns a facility id, not a name)
  ///
  /// In en, this message translates to:
  /// **'From your provider'**
  String get reportsSourceGeneric;

  /// Error shown when a PDF export fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create the PDF. Please try again in a moment.'**
  String get reportsExportError;

  /// Shown when a PDF export is requested but no identity is set yet
  ///
  /// In en, this message translates to:
  /// **'Add your health profile first to export a PDF.'**
  String get reportsExportNoIdentity;

  /// Title on the record-summary PDF document
  ///
  /// In en, this message translates to:
  /// **'Wumi Health — Record Summary'**
  String get reportsSummaryDocTitle;

  /// Sub-title on the record-summary PDF
  ///
  /// In en, this message translates to:
  /// **'Generated on {date}'**
  String reportsSummaryGeneratedOn(String date);

  /// Heading of the reports section in the record-summary PDF
  ///
  /// In en, this message translates to:
  /// **'Report files'**
  String get reportsSummarySectionReports;

  /// Footer note on the record-summary PDF
  ///
  /// In en, this message translates to:
  /// **'This summary was generated by the patient from Wumi Health. It lists the patient\'s own report files and identity; it is not a clinical document.'**
  String get reportsSummaryFooter;

  /// App-bar title of the in-app report viewer fallback
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get reportsViewerTitle;

  /// In-app viewer message for an unsupported file type
  ///
  /// In en, this message translates to:
  /// **'This file type can\'t be previewed in the app. Use the share menu to open it elsewhere.'**
  String get reportsViewerUnsupported;

  /// Debug jump-menu label for the patient reports list
  ///
  /// In en, this message translates to:
  /// **'Patient · Reports list'**
  String get debugScreenReports;

  /// App-bar title for the patient access-history screen (CONSENT-04)
  ///
  /// In en, this message translates to:
  /// **'Access history'**
  String get accessHistoryTitle;

  /// Empty state when the patient's record has no access history yet
  ///
  /// In en, this message translates to:
  /// **'No one has accessed this record yet. When a provider views it, you\'ll see exactly who and when.'**
  String get accessHistoryEmpty;

  /// Empty state when a filter (Views/Changes/Emergency) matches no access-history rows
  ///
  /// In en, this message translates to:
  /// **'No access of this kind yet. Switch to All to see everything, or check back later.'**
  String get accessHistoryEmptyFiltered;

  /// Error state copy for a failed access-history load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your access history. Check your connection and tap Retry.'**
  String get accessHistoryLoadError;

  /// Retry button on the access-history error state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get accessHistoryRetry;

  /// Load-more button that appends the next page of access-history receipts
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get accessHistoryLoadMore;

  /// High-visibility banner shown when a break-glass (emergency) access appears in the list (D3-24)
  ///
  /// In en, this message translates to:
  /// **'Emergency access — tap a highlighted entry for details.'**
  String get accessHistoryBreakGlassBanner;

  /// The per-row CRITICAL chip label on a break-glass access-history receipt
  ///
  /// In en, this message translates to:
  /// **'Emergency access'**
  String get accessHistoryEmergencyChip;

  /// Access-history filter chip — show all receipts
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get accessHistoryFilterAll;

  /// Access-history filter chip — show only record views
  ///
  /// In en, this message translates to:
  /// **'Views'**
  String get accessHistoryFilterViews;

  /// Access-history filter chip — show only changes (added/updated/removed/consent)
  ///
  /// In en, this message translates to:
  /// **'Changes'**
  String get accessHistoryFilterChanges;

  /// Access-history filter chip — show only break-glass (emergency) access
  ///
  /// In en, this message translates to:
  /// **'Emergency'**
  String get accessHistoryFilterEmergency;

  /// The P7 access-history receipt sentence: an enriched actor label followed by the friendly action phrase
  ///
  /// In en, this message translates to:
  /// **'{actor} {action}'**
  String accessHistoryReceiptLine(String actor, String action);

  /// Enriched actor label with name, role and facility
  ///
  /// In en, this message translates to:
  /// **'{name} ({role} · {facility})'**
  String accessHistoryActorFull(String name, String role, String facility);

  /// Enriched actor label with name and role (no facility)
  ///
  /// In en, this message translates to:
  /// **'{name} ({role})'**
  String accessHistoryActorRole(String name, String role);

  /// Actor label with name and facility (no role, e.g. a break-glass grant)
  ///
  /// In en, this message translates to:
  /// **'{name} ({facility})'**
  String accessHistoryActorFacility(String name, String facility);

  /// Neutral fallback actor label when the accessor could not be resolved
  ///
  /// In en, this message translates to:
  /// **'Someone'**
  String get accessHistoryUnknownActor;

  /// Friendly action phrase for a record view
  ///
  /// In en, this message translates to:
  /// **'viewed your record'**
  String get accessHistoryActionViewed;

  /// Friendly action phrase for a record addition
  ///
  /// In en, this message translates to:
  /// **'added to your record'**
  String get accessHistoryActionAdded;

  /// Friendly action phrase for a record update
  ///
  /// In en, this message translates to:
  /// **'updated your record'**
  String get accessHistoryActionUpdated;

  /// Friendly action phrase for a record deletion
  ///
  /// In en, this message translates to:
  /// **'removed part of your record'**
  String get accessHistoryActionRemoved;

  /// Friendly action phrase for a break-glass (emergency) access
  ///
  /// In en, this message translates to:
  /// **'used emergency access to your record'**
  String get accessHistoryActionBreakGlass;

  /// Friendly action phrase for a consent change
  ///
  /// In en, this message translates to:
  /// **'changed who can access your record'**
  String get accessHistoryActionConsentChange;

  /// Debug jump-menu label for the patient access-history screen
  ///
  /// In en, this message translates to:
  /// **'Patient · Access history'**
  String get debugScreenAccessHistory;

  /// Hero title on the immersive Glass-Sky Vault unlock gate (UI-SPEC §9)
  ///
  /// In en, this message translates to:
  /// **'Your Vault'**
  String get vaultGateTitle;

  /// Title on the inline Vault step-up sheet shown when a patient taps a masked/protected record in the timeline (D3-07 resolve-in-place)
  ///
  /// In en, this message translates to:
  /// **'Unlock to view this record'**
  String get vaultRevealSheetTitle;

  /// Accessible label for the close button on the inline Vault step-up sheet
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get vaultRevealClose;

  /// One-line subtitle under the Vault gate hero
  ///
  /// In en, this message translates to:
  /// **'Unlock to view your most sensitive records.'**
  String get vaultGateSubtitle;

  /// Primary biometric CTA on the Vault gate (UI-SPEC §9)
  ///
  /// In en, this message translates to:
  /// **'Unlock with fingerprint'**
  String get vaultGateBiometricCta;

  /// Prompt above the frosted keypad on the Vault gate
  ///
  /// In en, this message translates to:
  /// **'Enter your 6-digit PIN'**
  String get vaultGateEnterPin;

  /// The localized reason string shown in the OS biometric prompt for the Vault
  ///
  /// In en, this message translates to:
  /// **'Unlock your Wumi Health Vault'**
  String get vaultGateBiometricReason;

  /// Quiet link on the Vault gate that routes to the PIN reset screen
  ///
  /// In en, this message translates to:
  /// **'Forgot PIN?'**
  String get vaultGateForgotPin;

  /// Link on the Vault gate to retry the biometric prompt from the keypad
  ///
  /// In en, this message translates to:
  /// **'Use fingerprint instead'**
  String get vaultGateUseBiometric;

  /// Wrong-PIN error on the Vault gate with the remaining attempts before lockout
  ///
  /// In en, this message translates to:
  /// **'That PIN didn\'t match. {count, plural, =1{1 try left} other{{count} tries left}}, or reset your PIN.'**
  String vaultPinWrong(int count);

  /// Lockout message after 5 consecutive wrong PINs (server-enforced 15-min cooldown)
  ///
  /// In en, this message translates to:
  /// **'Too many tries. Your Vault is locked for a few minutes — reset your PIN to get back in sooner.'**
  String get vaultPinLocked;

  /// Generic Vault unlock/verify error (no codes/jargon)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t unlock your Vault right now. Please try again in a moment.'**
  String get vaultUnlockError;

  /// Offline state on the Vault gate/list — a live grant can't be verified offline (UI-SPEC §9)
  ///
  /// In en, this message translates to:
  /// **'Vault needs a connection to unlock.'**
  String get vaultOffline;

  /// Title on the mandatory 6-digit PIN set screen (Calm-Clinical, UI-SPEC §9)
  ///
  /// In en, this message translates to:
  /// **'Set your Vault PIN'**
  String get vaultSetPinTitle;

  /// Body copy on the PIN set screen
  ///
  /// In en, this message translates to:
  /// **'Choose a 6-digit PIN. You\'ll use it to unlock your Vault when fingerprint isn\'t available.'**
  String get vaultSetPinBody;

  /// Accessible label for the first (enter) PIN field on the set screen
  ///
  /// In en, this message translates to:
  /// **'New PIN'**
  String get vaultSetPinEnterLabel;

  /// Accessible label for the confirm PIN field on the set screen
  ///
  /// In en, this message translates to:
  /// **'Confirm PIN'**
  String get vaultSetPinConfirmLabel;

  /// Prompt shown above the confirm field once the first PIN is entered
  ///
  /// In en, this message translates to:
  /// **'Enter the same PIN again'**
  String get vaultSetPinConfirmPrompt;

  /// Mismatch error when the confirm PIN differs from the first
  ///
  /// In en, this message translates to:
  /// **'Those PINs don\'t match. Try entering them again.'**
  String get vaultSetPinMismatch;

  /// Strength hint when the chosen PIN is a trivial sequence/repeat
  ///
  /// In en, this message translates to:
  /// **'Avoid an obvious PIN like 000000 or 123456.'**
  String get vaultSetPinTooSimple;

  /// Primary CTA on the PIN set screen
  ///
  /// In en, this message translates to:
  /// **'Set Vault PIN'**
  String get vaultSetPinCta;

  /// Confirmation snackbar after setting the Vault PIN
  ///
  /// In en, this message translates to:
  /// **'Vault PIN set.'**
  String get vaultSetPinSuccess;

  /// Title on the PIN reset screen (email OTP, UI-SPEC §9)
  ///
  /// In en, this message translates to:
  /// **'Reset your Vault PIN'**
  String get vaultResetPinTitle;

  /// Body copy on the PIN reset screen (DF-35 email-code path)
  ///
  /// In en, this message translates to:
  /// **'We sent a 6-digit code to {email}. Enter it, then choose a new PIN. Your current PIN stops working once you set a new one.'**
  String vaultResetPinBody(String email);

  /// Accessible label for the 6-digit email-code field on the reset screen
  ///
  /// In en, this message translates to:
  /// **'Reset code'**
  String get vaultResetPinCodeLabel;

  /// Primary CTA on the PIN reset screen
  ///
  /// In en, this message translates to:
  /// **'Reset PIN'**
  String get vaultResetPinCta;

  /// Confirm-dialog title before sending the reset code (UI-SPEC §9 copy contract)
  ///
  /// In en, this message translates to:
  /// **'Reset your Vault PIN?'**
  String get vaultResetPinConfirmTitle;

  /// Confirm-dialog body before sending the reset code (verbatim UI-SPEC §9)
  ///
  /// In en, this message translates to:
  /// **'We\'ll send a code to {email} to set a new 6-digit PIN. Your current PIN stops working once you set a new one.'**
  String vaultResetPinConfirmBody(String email);

  /// Confirm action on the PIN-reset confirm dialog
  ///
  /// In en, this message translates to:
  /// **'Send code'**
  String get vaultResetPinConfirmCta;

  /// Wrong/expired reset-code error on the PIN reset screen
  ///
  /// In en, this message translates to:
  /// **'That code is incorrect or expired. Check the latest email and try again.'**
  String get vaultResetCodeWrong;

  /// Shown on the reset screen when the signed-in email can't be resolved
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t find your email to send a reset code. Please sign in again.'**
  String get vaultResetNoEmail;

  /// Body copy on the PIN reset screen (DF-49 account-password proof path)
  ///
  /// In en, this message translates to:
  /// **'Forgot your Vault PIN? Confirm your account password to set a new 6-digit PIN. Your current PIN stops working once you set a new one.'**
  String get vaultResetPinBodyPassword;

  /// Label for the account-password field on the Vault PIN reset screen
  ///
  /// In en, this message translates to:
  /// **'Account password'**
  String get vaultResetPinPasswordLabel;

  /// Label for the new 6-digit PIN field on the Vault PIN reset screen
  ///
  /// In en, this message translates to:
  /// **'New PIN'**
  String get vaultResetPinNewLabel;

  /// Error shown when the account password proof fails on the Vault PIN reset screen
  ///
  /// In en, this message translates to:
  /// **'That password is incorrect. Check it and try again.'**
  String get vaultResetPinWrongPassword;

  /// Error when a Vault PIN change is attempted without proof (DF-49 pin_change_requires_proof)
  ///
  /// In en, this message translates to:
  /// **'For your security, confirm your current PIN or account password to change your Vault PIN.'**
  String get vaultChangePinRequiresProof;

  /// Opt-in toggle to store the PIN in the device keystore for biometric unlock (DF-49 Option A)
  ///
  /// In en, this message translates to:
  /// **'Unlock with fingerprint next time'**
  String get vaultEnableBiometricLabel;

  /// App-bar title on the unlocked curated Vault list (Warm Depth, UI-SPEC §9)
  ///
  /// In en, this message translates to:
  /// **'Your Vault'**
  String get vaultListTitle;

  /// Empty-state heading on the unlocked Vault list
  ///
  /// In en, this message translates to:
  /// **'Your Vault is empty'**
  String get vaultListEmptyTitle;

  /// Empty-state body on the unlocked Vault list (verbatim UI-SPEC §9)
  ///
  /// In en, this message translates to:
  /// **'Add a sensitive record from its menu to keep it behind an extra lock.'**
  String get vaultListEmptyBody;

  /// Load-error copy on the unlocked Vault list
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your Vault. Check your connection and tap Retry.'**
  String get vaultListLoadError;

  /// Retry button on the Vault list error state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get vaultListRetry;

  /// Row title for a vaulted encounter (the membership row carries no clinical title — ENGINEERING.md §2)
  ///
  /// In en, this message translates to:
  /// **'Protected visit'**
  String get vaultItemEncounter;

  /// Row title for a vaulted diagnostic report
  ///
  /// In en, this message translates to:
  /// **'Protected report'**
  String get vaultItemReport;

  /// Row title for a vaulted observation/vital
  ///
  /// In en, this message translates to:
  /// **'Protected result'**
  String get vaultItemObservation;

  /// Row title for a vaulted medication request
  ///
  /// In en, this message translates to:
  /// **'Protected prescription'**
  String get vaultItemMedication;

  /// Row title for a vaulted allergy
  ///
  /// In en, this message translates to:
  /// **'Protected allergy'**
  String get vaultItemAllergy;

  /// Row title for a vaulted condition
  ///
  /// In en, this message translates to:
  /// **'Protected condition'**
  String get vaultItemCondition;

  /// Row title for a vaulted attachment
  ///
  /// In en, this message translates to:
  /// **'Protected file'**
  String get vaultItemAttachment;

  /// Caption under a Vault list row showing when it was added
  ///
  /// In en, this message translates to:
  /// **'Added {date}'**
  String vaultItemAddedOn(String date);

  /// Remove action on a Vault list row (UI-SPEC §9)
  ///
  /// In en, this message translates to:
  /// **'Remove from Vault'**
  String get vaultRemoveCta;

  /// Remove-from-Vault confirm title (verbatim UI-SPEC §9)
  ///
  /// In en, this message translates to:
  /// **'Remove from Vault?'**
  String get vaultRemoveConfirmTitle;

  /// Remove-from-Vault confirm body (verbatim UI-SPEC §9)
  ///
  /// In en, this message translates to:
  /// **'{item} will no longer need the extra Vault lock to view. It stays in your record.'**
  String vaultRemoveConfirmBody(String item);

  /// Confirm action on the Remove-from-Vault dialog
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get vaultRemoveConfirmCta;

  /// Confirmation snackbar after removing a record from the Vault
  ///
  /// In en, this message translates to:
  /// **'Removed from Vault.'**
  String get vaultRemoveSuccess;

  /// Shown when a curation action fails because the grant expired (vault_locked)
  ///
  /// In en, this message translates to:
  /// **'Your Vault re-locked. Unlock again to make changes.'**
  String get vaultLocked;

  /// Add-to-Vault action on a timeline record detail (UI-SPEC §9 curation)
  ///
  /// In en, this message translates to:
  /// **'Add to Vault'**
  String get vaultAddToVaultCta;

  /// Confirmation snackbar after adding a record to the Vault
  ///
  /// In en, this message translates to:
  /// **'Added to Vault. It\'s now behind an extra lock.'**
  String get vaultAddSuccess;

  /// App-bar action on Records that re-locks the Vault immediately while a grant is live (founder Option 1)
  ///
  /// In en, this message translates to:
  /// **'Lock vault'**
  String get vaultLockNowCta;

  /// Per-record action in the detail sheet that re-masks just this revealed record (founder issue 3)
  ///
  /// In en, this message translates to:
  /// **'Lock this record'**
  String get vaultLockRecordCta;

  /// Confirmation snackbar after the user taps Lock vault (api_vault_lock)
  ///
  /// In en, this message translates to:
  /// **'Vault locked. Protected records need your PIN again.'**
  String get vaultLockedSnack;

  /// Generic Vault curation (add/remove) error
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update your Vault right now. Please try again in a moment.'**
  String get vaultActionError;

  /// Debug jump-menu label for the Vault unlock gate
  ///
  /// In en, this message translates to:
  /// **'Patient · Vault (unlock gate)'**
  String get debugScreenVaultGate;

  /// Debug jump-menu label for the Vault PIN set screen
  ///
  /// In en, this message translates to:
  /// **'Patient · Vault PIN (set)'**
  String get debugScreenVaultPinSet;

  /// Debug jump-menu label for the Vault PIN reset screen
  ///
  /// In en, this message translates to:
  /// **'Patient · Vault PIN (reset)'**
  String get debugScreenVaultPinReset;

  /// App bar title for the Settings hub (UI-SPEC §10)
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// Settings hub row for the Appearance picker
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsSectionAppearance;

  /// Settings hub subtitle under the Appearance row
  ///
  /// In en, this message translates to:
  /// **'Theme and light or dark mode'**
  String get settingsAppearanceSubtitle;

  /// Settings hub row for Security Settings
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get settingsSectionSecurity;

  /// Settings hub subtitle under the Security row
  ///
  /// In en, this message translates to:
  /// **'Sign-in, biometrics and session'**
  String get settingsSecuritySubtitle;

  /// App bar title for the Appearance picker (D3-32)
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearanceTitle;

  /// Heading above the 3 theme swatch cards
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get appearanceThemeHeading;

  /// Heading above the Light/Dark/System segmented control
  ///
  /// In en, this message translates to:
  /// **'Mode'**
  String get appearanceModeHeading;

  /// Light mode segment label
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get appearanceModeLight;

  /// Dark mode segment label
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get appearanceModeDark;

  /// System (follow OS) mode segment label
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get appearanceModeSystem;

  /// Semantic label indicating the currently-selected theme card
  ///
  /// In en, this message translates to:
  /// **'Selected'**
  String get appearanceThemeSelected;

  /// Small label on the mini preview inside each theme swatch card
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get appearancePreviewLabel;

  /// Debug jump-menu label for the Settings hub
  ///
  /// In en, this message translates to:
  /// **'Patient · Settings (hub)'**
  String get debugScreenSettings;

  /// Debug jump-menu label for the Appearance picker
  ///
  /// In en, this message translates to:
  /// **'Patient · Appearance (theme picker)'**
  String get debugScreenAppearance;

  /// Patient lookup screen title / clinician worklist find-patient CTA (ENC-01)
  ///
  /// In en, this message translates to:
  /// **'Find patient'**
  String get clinicianLookupTitle;

  /// Primary CTA on the lookup screen — opens the QR scan surface
  ///
  /// In en, this message translates to:
  /// **'Scan health card'**
  String get clinicianLookupScanCta;

  /// Subtitle under the Scan health card CTA
  ///
  /// In en, this message translates to:
  /// **'Scan the patient\'s QR health card to open their record'**
  String get clinicianLookupScanSubtitle;

  /// Divider between the scan CTA and the CNIC fallback field
  ///
  /// In en, this message translates to:
  /// **'or enter a CNIC'**
  String get clinicianLookupOr;

  /// Label for the CNIC fallback lookup field
  ///
  /// In en, this message translates to:
  /// **'CNIC'**
  String get clinicianLookupCnicLabel;

  /// Helper text for the CNIC lookup field
  ///
  /// In en, this message translates to:
  /// **'13 digits — shown as XXXXX-XXXXXXX-X'**
  String get clinicianLookupCnicHelper;

  /// Validation message when the CNIC is not 13 digits
  ///
  /// In en, this message translates to:
  /// **'Enter a 13-digit CNIC.'**
  String get clinicianLookupCnicInvalid;

  /// Button that runs the CNIC lookup
  ///
  /// In en, this message translates to:
  /// **'Look up'**
  String get clinicianLookupLookUp;

  /// App ID line on the lookup-result card and the record header
  ///
  /// In en, this message translates to:
  /// **'App ID {appId}'**
  String clinicianLookupAppId(String appId);

  /// Status chip when the looked-up record has no account yet
  ///
  /// In en, this message translates to:
  /// **'Unclaimed'**
  String get clinicianLookupChipUnclaimed;

  /// Status chip when the looked-up record is a claimed account
  ///
  /// In en, this message translates to:
  /// **'Active account'**
  String get clinicianLookupChipActive;

  /// CTA that opens the record via the treatment bootstrap
  ///
  /// In en, this message translates to:
  /// **'Start encounter'**
  String get clinicianLookupStartEncounter;

  /// CTA on an already-active record (open, never re-claim)
  ///
  /// In en, this message translates to:
  /// **'Open existing record'**
  String get clinicianLookupOpenExisting;

  /// CTA offered when no patient was found for the CNIC
  ///
  /// In en, this message translates to:
  /// **'Register new patient'**
  String get clinicianLookupRegisterNew;

  /// Always-visible link on the lookup landing that routes to register a new patient
  ///
  /// In en, this message translates to:
  /// **'Patient not registered? Register new'**
  String get clinicianLookupRegisterPrompt;

  /// Heading for the lookup not-found state
  ///
  /// In en, this message translates to:
  /// **'No patient found'**
  String get clinicianLookupNotFoundTitle;

  /// Body copy for the lookup not-found state
  ///
  /// In en, this message translates to:
  /// **'No patient found for that CNIC. Check the number, or register a new patient.'**
  String get clinicianLookupNotFoundBody;

  /// Generic lookup failure copy
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t look up this patient. Check your connection and tap Retry.'**
  String get clinicianLookupError;

  /// Retry button on clinician error states
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get clinicianRetry;

  /// Purpose-of-use selector title (captured before the audited open, D4-10)
  ///
  /// In en, this message translates to:
  /// **'Why are you accessing this record?'**
  String get clinicianPurposeTitle;

  /// Purpose-of-use option: treatment
  ///
  /// In en, this message translates to:
  /// **'Treatment'**
  String get clinicianPurposeTreatment;

  /// Purpose-of-use option: emergency
  ///
  /// In en, this message translates to:
  /// **'Emergency'**
  String get clinicianPurposeEmergency;

  /// Purpose-of-use option: administrative
  ///
  /// In en, this message translates to:
  /// **'Administrative'**
  String get clinicianPurposeAdministrative;

  /// Confirm the purpose-of-use and open the record
  ///
  /// In en, this message translates to:
  /// **'Open record'**
  String get clinicianPurposeContinue;

  /// Error when the treatment bootstrap open fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this record right now. Check your connection and try again.'**
  String get clinicianOpenFailed;

  /// QR scan screen title (Glass Sky hero)
  ///
  /// In en, this message translates to:
  /// **'Scan health card'**
  String get clinicianScanTitle;

  /// One-line instruction over the scan frame
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the patient\'s QR health card.'**
  String get clinicianScanInstruction;

  /// Heading when camera permission is denied
  ///
  /// In en, this message translates to:
  /// **'Camera access is off'**
  String get clinicianScanCameraDeniedTitle;

  /// Body copy when camera permission is denied
  ///
  /// In en, this message translates to:
  /// **'Camera access is off. Enable it in Settings to scan, or enter a CNIC instead.'**
  String get clinicianScanCameraDeniedBody;

  /// Fallback action that returns to the CNIC field when the camera is unavailable
  ///
  /// In en, this message translates to:
  /// **'Enter CNIC'**
  String get clinicianScanEnterCnic;

  /// Title of the opened patient record screen
  ///
  /// In en, this message translates to:
  /// **'Patient record'**
  String get clinicianRecordTitle;

  /// Honest seam note on the minimal record screen (full history lands in a later plan)
  ///
  /// In en, this message translates to:
  /// **'Record opened for treatment. The full clinical summary and cross-facility history arrive in the next update.'**
  String get clinicianRecordOpenedNote;

  /// Section header for the identity block on the record screen
  ///
  /// In en, this message translates to:
  /// **'Identity'**
  String get clinicianRecordSectionIdentity;

  /// Label for the patient's date of birth on the record screen
  ///
  /// In en, this message translates to:
  /// **'Date of birth'**
  String get clinicianRecordDob;

  /// Label for the patient's gender on the record screen
  ///
  /// In en, this message translates to:
  /// **'Gender'**
  String get clinicianRecordGender;

  /// Label for the patient's CNIC on the record screen
  ///
  /// In en, this message translates to:
  /// **'CNIC'**
  String get clinicianRecordCnic;

  /// Consent-posture chip on the point-of-care record (Private is the default posture)
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get clinicianRecordPrivateBadge;

  /// Empty state on the point-of-care history when the patient has no visible records
  ///
  /// In en, this message translates to:
  /// **'No records at any facility yet. Anything you document now becomes the start of this patient\'s history.'**
  String get clinicianRecordEmpty;

  /// Error state on the point-of-care record load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this record. Check your connection and tap Retry.'**
  String get clinicianRecordLoadError;

  /// Retry button on the point-of-care record error state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get clinicianRecordRetry;

  /// Summary header section: allergies (flagged highest)
  ///
  /// In en, this message translates to:
  /// **'Allergies'**
  String get clinicianSummarySectionAllergies;

  /// Summary header section: active problems (conditions)
  ///
  /// In en, this message translates to:
  /// **'Active problems'**
  String get clinicianSummarySectionProblems;

  /// Summary header section: current medications
  ///
  /// In en, this message translates to:
  /// **'Current medications'**
  String get clinicianSummarySectionMedications;

  /// Summary header section: recent results
  ///
  /// In en, this message translates to:
  /// **'Recent results'**
  String get clinicianSummarySectionResults;

  /// Section header above the reused cross-facility timeline
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get clinicianSummarySectionHistory;

  /// The high-priority allergy chip label (accompanies the warning icon)
  ///
  /// In en, this message translates to:
  /// **'Allergy'**
  String get clinicianSummaryAllergyFlag;

  /// Verification-status chip for a provider-confirmed fact
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get clinicianSummaryConfirmed;

  /// Verification-status chip for a patient-asserted / provisional fact
  ///
  /// In en, this message translates to:
  /// **'Unconfirmed'**
  String get clinicianSummaryUnconfirmed;

  /// Fallback label for a free-note (uncoded) fact whose detail lives in the full record
  ///
  /// In en, this message translates to:
  /// **'Recorded (see full record)'**
  String get clinicianSummaryUnspecifiedFact;

  /// Quiet empty state within a summary group with nothing to show
  ///
  /// In en, this message translates to:
  /// **'None recorded.'**
  String get clinicianSummaryNone;

  /// Quiet restricted state shown for a category the provider has no consent on (D4-13)
  ///
  /// In en, this message translates to:
  /// **'Restricted — request access'**
  String get clinicianSummaryRestricted;

  /// Register-new-patient screen title + submit CTA
  ///
  /// In en, this message translates to:
  /// **'Register patient'**
  String get clinicianRegisterTitle;

  /// Given-name field label on the register form
  ///
  /// In en, this message translates to:
  /// **'Given name'**
  String get clinicianRegisterGivenName;

  /// Family-name field label on the register form
  ///
  /// In en, this message translates to:
  /// **'Family name'**
  String get clinicianRegisterFamilyName;

  /// Date-of-birth field label on the register form
  ///
  /// In en, this message translates to:
  /// **'Date of birth'**
  String get clinicianRegisterDob;

  /// Gender field label on the register form
  ///
  /// In en, this message translates to:
  /// **'Gender'**
  String get clinicianRegisterGender;

  /// Gender option: male
  ///
  /// In en, this message translates to:
  /// **'Male'**
  String get clinicianGenderMale;

  /// Gender option: female
  ///
  /// In en, this message translates to:
  /// **'Female'**
  String get clinicianGenderFemale;

  /// Gender option: other
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get clinicianGenderOther;

  /// Phone field label on the register form
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get clinicianRegisterPhone;

  /// Validation message for an invalid phone number
  ///
  /// In en, this message translates to:
  /// **'Enter a valid Pakistani phone number.'**
  String get clinicianRegisterPhoneInvalid;

  /// Optional email field label on the register form
  ///
  /// In en, this message translates to:
  /// **'Email (optional)'**
  String get clinicianRegisterEmail;

  /// Quiet inline note when no email is entered (D2-05 printed-code path)
  ///
  /// In en, this message translates to:
  /// **'No email — we\'ll generate a printed claim code for the patient.'**
  String get clinicianRegisterEmailNote;

  /// Quiet inline note when an email IS entered (D2-05 temp-password path)
  ///
  /// In en, this message translates to:
  /// **'With an email, the patient gets a sign-in email to claim their record.'**
  String get clinicianRegisterEmailPathNote;

  /// Generic required-field validation message on the register form
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get clinicianRegisterRequired;

  /// Honest inline chip beside the CNIC field label — the CNIC is not e-KYC verified (NADRA seam)
  ///
  /// In en, this message translates to:
  /// **'unverified'**
  String get clinicianRegisterUnverifiedChip;

  /// Title of the registration-success dialog
  ///
  /// In en, this message translates to:
  /// **'Patient registered'**
  String get clinicianRegisterSuccessTitle;

  /// Success copy for the printed-code (no-email) claim path
  ///
  /// In en, this message translates to:
  /// **'Give the patient this claim code to sign up: {code}'**
  String clinicianRegisterSuccessPrinted(String code);

  /// Success copy for the email (temp-password) claim path — honest about the delivery seam
  ///
  /// In en, this message translates to:
  /// **'This patient will get a sign-in email. Until automated email delivery is wired (email gateway), give them this claim code to sign up: {code}'**
  String clinicianRegisterSuccessEmail(String code);

  /// Dismiss the registration-success dialog
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get clinicianRegisterDone;

  /// Generic registration failure copy
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t register this patient. Check your connection and try again.'**
  String get clinicianRegisterError;

  /// Title when a duplicate CLAIMED CNIC is registered (open, never re-claim)
  ///
  /// In en, this message translates to:
  /// **'This CNIC already has an active account'**
  String get clinicianRegisterAlreadyActiveTitle;

  /// Body when a duplicate CLAIMED CNIC is registered
  ///
  /// In en, this message translates to:
  /// **'A patient with this CNIC already has an active account. Open their existing record instead of registering a new one.'**
  String get clinicianRegisterAlreadyActiveBody;

  /// CTA that opens the existing (claimed) record from the register outcome
  ///
  /// In en, this message translates to:
  /// **'Open existing record'**
  String get clinicianRegisterOpenExisting;

  /// Title when a duplicate UNCLAIMED CNIC is registered (route to claim-probe)
  ///
  /// In en, this message translates to:
  /// **'We found a record for this CNIC'**
  String get clinicianRegisterDuplicateTitle;

  /// Body when a duplicate UNCLAIMED CNIC is registered. Must NOT tell the clinician to claim the record: claiming is the patient's own journey and needs a claim code the patient holds, so a clinician cannot complete it (S3 / DF-138). It tells them what they CAN do (open it) and what to tell the patient.
  ///
  /// In en, this message translates to:
  /// **'A record already exists for this CNIC and hasn\'t been claimed yet. Open it to check whether it\'s your patient\'s record. Your patient can claim it themselves in the Wumi Health app using their CNIC.'**
  String get clinicianRegisterDuplicateBody;

  /// CTA routing to the claim-probe for a duplicate unclaimed CNIC
  ///
  /// In en, this message translates to:
  /// **'Check this record'**
  String get clinicianRegisterDuplicateProbe;

  /// SnackBar copy when a patient registration is queued offline (P-12)
  ///
  /// In en, this message translates to:
  /// **'Pending sync — saved offline, will sync when connected.'**
  String get clinicianRegisterPendingSync;

  /// SnackBar copy when a patient registration is queued offline and a photo was selected
  ///
  /// In en, this message translates to:
  /// **'Pending sync — saved offline, will sync when connected. Photo upload requires a connection and was not queued.'**
  String get clinicianRegisterPendingSyncWithPhoto;

  /// Action to capture an optional patient photo (DF-41)
  ///
  /// In en, this message translates to:
  /// **'Add patient photo'**
  String get clinicianPhotoAdd;

  /// Action to replace the captured patient photo
  ///
  /// In en, this message translates to:
  /// **'Retake photo'**
  String get clinicianPhotoRetake;

  /// Photo source option: camera
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get clinicianPhotoCamera;

  /// Photo source option: gallery
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get clinicianPhotoGallery;

  /// Error when photo capture/compression fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t add that photo. Try again.'**
  String get clinicianPhotoFailed;

  /// Section header for the clinician screen jump list in the debug menu
  ///
  /// In en, this message translates to:
  /// **'Clinician screens'**
  String get debugClinicianSection;

  /// Debug jump-menu label for the clinician patient lookup
  ///
  /// In en, this message translates to:
  /// **'Clinician · Patient lookup (scan + CNIC)'**
  String get debugScreenClinicianLookup;

  /// Debug jump-menu label for the QR scan surface
  ///
  /// In en, this message translates to:
  /// **'Clinician · Scan health card'**
  String get debugScreenClinicianScan;

  /// Debug jump-menu label for the register-new-patient screen
  ///
  /// In en, this message translates to:
  /// **'Clinician · Register patient'**
  String get debugScreenClinicianRegister;

  /// Debug jump-menu label for the point-of-care record (summary header + timeline)
  ///
  /// In en, this message translates to:
  /// **'Clinician · Patient record (summary + history)'**
  String get debugScreenClinicianRecord;

  /// Debug jump-menu label for the provider-badge QR screen
  ///
  /// In en, this message translates to:
  /// **'Clinician · My provider badge'**
  String get debugScreenClinicianBadge;

  /// Debug jump-menu label for the patient-side scan-provider-badge screen (seeds a badge token)
  ///
  /// In en, this message translates to:
  /// **'Patient · Scan provider badge'**
  String get debugScreenScanProviderBadge;

  /// App-bar title for the provider-badge QR screen (DF-45)
  ///
  /// In en, this message translates to:
  /// **'My provider badge'**
  String get providerBadgeTitle;

  /// One-line explanation of what the provider badge does
  ///
  /// In en, this message translates to:
  /// **'Ask a patient to scan this to share their record with you.'**
  String get providerBadgeInstruction;

  /// Privacy reassurance line on the provider badge (the token carries no PHI)
  ///
  /// In en, this message translates to:
  /// **'Your badge holds only a secure code — never patient data.'**
  String get providerBadgeReassurance;

  /// Label above the text-equivalent badge code (a11y equivalent of the QR)
  ///
  /// In en, this message translates to:
  /// **'Badge ID'**
  String get providerBadgeCodeLabel;

  /// Screen-reader label for the provider-badge QR image
  ///
  /// In en, this message translates to:
  /// **'QR code for your provider badge. A patient scans it to share their record with you.'**
  String get providerBadgeQrSemanticsLabel;

  /// Button that rotates the provider badge token
  ///
  /// In en, this message translates to:
  /// **'Regenerate badge'**
  String get providerBadgeRegenerateCta;

  /// Confirm dialog title for rotating the provider badge
  ///
  /// In en, this message translates to:
  /// **'Regenerate your badge?'**
  String get providerBadgeRegenerateConfirmTitle;

  /// Confirm dialog body for rotating the provider badge
  ///
  /// In en, this message translates to:
  /// **'Your current badge QR will stop working — anyone you\'ve shared it with must scan the new one.'**
  String get providerBadgeRegenerateConfirmBody;

  /// Snackbar after a successful badge rotation
  ///
  /// In en, this message translates to:
  /// **'New badge ready. Your old QR no longer works.'**
  String get providerBadgeRegenerateSuccess;

  /// Snackbar/inline error when a badge rotation fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t regenerate your badge. Check your connection and try again.'**
  String get providerBadgeRegenerateError;

  /// Calm cooldown message when the badge rotation rate limit trips
  ///
  /// In en, this message translates to:
  /// **'You\'ve regenerated your badge several times. Wait a little while before trying again.'**
  String get providerBadgeRegenerateRateLimited;

  /// Error state when the provider badge fails to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your badge. Check your connection and tap Retry.'**
  String get providerBadgeError;

  /// Retry button on the provider-badge error state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get providerBadgeRetry;

  /// Cancel button in the provider-badge regenerate dialog
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get providerBadgeCancel;

  /// App-bar title for the patient-side scan-provider-badge screen
  ///
  /// In en, this message translates to:
  /// **'Scan provider badge'**
  String get scanProviderBadgeTitle;

  /// Instruction band over the scan-provider-badge camera
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the provider\'s badge to share your record with them.'**
  String get scanProviderBadgeInstruction;

  /// Camera-denied title on the scan-provider-badge screen
  ///
  /// In en, this message translates to:
  /// **'Camera access is off'**
  String get scanProviderBadgeCameraDeniedTitle;

  /// Camera-denied body on the scan-provider-badge screen
  ///
  /// In en, this message translates to:
  /// **'Enable camera access in Settings to scan a provider\'s badge, or grant access from the directory instead.'**
  String get scanProviderBadgeCameraDeniedBody;

  /// Back button on the scan-provider-badge camera-denied state
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get scanProviderBadgeBack;

  /// Title when a scanned provider badge doesn't resolve
  ///
  /// In en, this message translates to:
  /// **'Badge not recognized'**
  String get scanProviderBadgeNotFoundTitle;

  /// Body when a scanned provider badge doesn't resolve
  ///
  /// In en, this message translates to:
  /// **'That badge didn\'t match an active provider. Ask them to show it again, or search the directory instead.'**
  String get scanProviderBadgeNotFoundBody;

  /// Error when resolving a scanned provider badge fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read that badge. Check your connection and try again.'**
  String get scanProviderBadgeError;

  /// Confirm-share title after resolving a provider badge
  ///
  /// In en, this message translates to:
  /// **'Share your record with {provider}?'**
  String scanProviderBadgeConfirmTitle(String provider);

  /// Confirm-share body after resolving a provider badge
  ///
  /// In en, this message translates to:
  /// **'They\'ll be able to see your whole record while they\'re treating you. You can revoke this anytime in Manage access.'**
  String get scanProviderBadgeConfirmBody;

  /// Confirm button that grants consent to the scanned provider
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get scanProviderBadgeConfirmShare;

  /// Cancel button on the scan-provider-badge confirm
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get scanProviderBadgeConfirmCancel;

  /// Success snackbar after granting consent via a scanned badge
  ///
  /// In en, this message translates to:
  /// **'Shared. {provider} can now see your record.'**
  String scanProviderBadgeGranted(String provider);

  /// Secondary CTA on the consent list to grant access by scanning a provider's badge (DF-45 alternative to directory search)
  ///
  /// In en, this message translates to:
  /// **'Scan a provider\'s badge'**
  String get consentScanProviderBadgeCta;

  /// Encounter documentation screen title (no patient name)
  ///
  /// In en, this message translates to:
  /// **'New encounter'**
  String get encounterTitle;

  /// Encounter screen title with the patient name
  ///
  /// In en, this message translates to:
  /// **'New encounter · {name}'**
  String encounterTitleFor(String name);

  /// Encounter form section header — coded class
  ///
  /// In en, this message translates to:
  /// **'Visit type'**
  String get encounterSectionVisitType;

  /// Encounter form section header — encrypted hybrid note
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get encounterSectionNote;

  /// Encounter form section header — ICD-10 diagnoses
  ///
  /// In en, this message translates to:
  /// **'Diagnoses'**
  String get encounterSectionDiagnoses;

  /// Encounter form section header — configurable vitals
  ///
  /// In en, this message translates to:
  /// **'Vitals'**
  String get encounterSectionVitals;

  /// Encounter reason field label
  ///
  /// In en, this message translates to:
  /// **'Reason for visit'**
  String get encounterReasonLabel;

  /// Validation message when the reason is empty
  ///
  /// In en, this message translates to:
  /// **'Add a reason for this visit.'**
  String get encounterReasonRequired;

  /// Encounter free-text note field label
  ///
  /// In en, this message translates to:
  /// **'Clinical note'**
  String get encounterNoteLabel;

  /// Encounter assessment/plan field label
  ///
  /// In en, this message translates to:
  /// **'Assessment & plan'**
  String get encounterAssessmentLabel;

  /// Encounter class chip — AMB
  ///
  /// In en, this message translates to:
  /// **'Outpatient'**
  String get encounterClassOutpatient;

  /// Encounter class chip — EMER
  ///
  /// In en, this message translates to:
  /// **'Emergency'**
  String get encounterClassEmergency;

  /// Encounter class chip — IMP
  ///
  /// In en, this message translates to:
  /// **'Inpatient'**
  String get encounterClassInpatient;

  /// Encounter class chip — VR
  ///
  /// In en, this message translates to:
  /// **'Telehealth'**
  String get encounterClassTelehealth;

  /// Diagnosis coded-search field hint
  ///
  /// In en, this message translates to:
  /// **'Search ICD-10 or type…'**
  String get encounterDiagnosisSearchHint;

  /// Diagnosis search failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t search diagnoses. Check your connection and try again.'**
  String get encounterDiagnosisSearchError;

  /// Free-text diagnosis fallback action
  ///
  /// In en, this message translates to:
  /// **'Add \'{query}\' (not listed)'**
  String encounterDiagnosisFreeText(String query);

  /// Empty state for the diagnoses list
  ///
  /// In en, this message translates to:
  /// **'No diagnoses yet.'**
  String get encounterDiagnosisEmpty;

  /// Add-a-vital action label
  ///
  /// In en, this message translates to:
  /// **'Add a vital'**
  String get encounterVitalsAdd;

  /// Out-of-range status chip for a vital
  ///
  /// In en, this message translates to:
  /// **'Out of range'**
  String get encounterVitalOutOfRange;

  /// Primary CTA to finalize a draft encounter
  ///
  /// In en, this message translates to:
  /// **'Finalize encounter'**
  String get encounterFinalizeCta;

  /// Primary CTA on a finalized encounter
  ///
  /// In en, this message translates to:
  /// **'Add addendum'**
  String get encounterAddendumCta;

  /// Encounter lifecycle chip — in-progress draft
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get encounterChipDraft;

  /// Encounter lifecycle chip — finished
  ///
  /// In en, this message translates to:
  /// **'Finalized'**
  String get encounterChipFinalized;

  /// Encounter lifecycle chip — post-finalize addendum
  ///
  /// In en, this message translates to:
  /// **'Amended'**
  String get encounterChipAmended;

  /// Quiet auto-save indicator
  ///
  /// In en, this message translates to:
  /// **'Draft saved'**
  String get encounterDraftSaved;

  /// Finalize confirm dialog title
  ///
  /// In en, this message translates to:
  /// **'Finalize this encounter?'**
  String get encounterFinalizeConfirmTitle;

  /// Finalize confirm dialog body (04-UI-SPEC)
  ///
  /// In en, this message translates to:
  /// **'Once finalized, the note, diagnoses and vitals are locked. You can still add a timestamped addendum, but you can\'t edit what\'s here. Orders and prescriptions already placed are unaffected.'**
  String get encounterFinalizeConfirmBody;

  /// Finalize confirm button
  ///
  /// In en, this message translates to:
  /// **'Finalize'**
  String get encounterFinalizeConfirmCta;

  /// Success toast after finalizing
  ///
  /// In en, this message translates to:
  /// **'Encounter finalized.'**
  String get encounterFinalizedToast;

  /// Overflow-menu action to discard the draft
  ///
  /// In en, this message translates to:
  /// **'Discard draft'**
  String get encounterDiscardAction;

  /// Discard confirm dialog title
  ///
  /// In en, this message translates to:
  /// **'Discard this draft?'**
  String get encounterDiscardConfirmTitle;

  /// Discard confirm dialog body (04-UI-SPEC)
  ///
  /// In en, this message translates to:
  /// **'This deletes the unsaved encounter for {name} — notes, vitals, and any un-placed orders. Placed orders and prescriptions are already on the record and stay. This can\'t be undone.'**
  String encounterDiscardConfirmBody(String name);

  /// Discard confirm button
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get encounterDiscardConfirmCta;

  /// Addendum dialog title
  ///
  /// In en, this message translates to:
  /// **'Add an addendum'**
  String get encounterAddendumTitle;

  /// Addendum dialog helper text (04-UI-SPEC)
  ///
  /// In en, this message translates to:
  /// **'The finalized note stays unchanged; your addition is timestamped and attributed to you.'**
  String get encounterAddendumHint;

  /// Addendum dialog save button
  ///
  /// In en, this message translates to:
  /// **'Add addendum'**
  String get encounterAddendumSave;

  /// Success toast after adding an addendum
  ///
  /// In en, this message translates to:
  /// **'Addendum added.'**
  String get encounterAddendumSavedToast;

  /// Offline write-failure message (draft kept)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save this right now. Your draft is kept — check your connection and try again.'**
  String get encounterErrorOffline;

  /// Child-write-on-finalized error
  ///
  /// In en, this message translates to:
  /// **'This encounter is finalized — changes are locked. Add a timestamped addendum instead.'**
  String get encounterErrorLocked;

  /// Re-save-on-finalized error
  ///
  /// In en, this message translates to:
  /// **'This encounter is already finalized — you can only add an addendum.'**
  String get encounterErrorNotEditable;

  /// Encounter-not-found error
  ///
  /// In en, this message translates to:
  /// **'This encounter no longer exists. Your draft is kept.'**
  String get encounterErrorNotFound;

  /// Permission-denied write error
  ///
  /// In en, this message translates to:
  /// **'You don\'t have permission to document at this facility.'**
  String get encounterErrorPermission;

  /// Generic write-failure message (draft kept)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save this right now. Your draft is kept — check your connection and try again.'**
  String get encounterErrorGeneric;

  /// Debug jump-menu entry for the encounter documentation screen
  ///
  /// In en, this message translates to:
  /// **'Clinician · Document encounter'**
  String get debugScreenClinicianEncounter;

  /// Point-of-care record action to open/start encounter documentation
  ///
  /// In en, this message translates to:
  /// **'Document encounter'**
  String get recordDocumentEncounterCta;

  /// Draft-restore banner shown when a saved local draft is found on open
  ///
  /// In en, this message translates to:
  /// **'You have an unsaved encounter for {name} from {time}. Resume or discard?'**
  String encounterRestoreBanner(String name, String time);

  /// Draft-restore banner — resume the saved draft
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get encounterRestoreResume;

  /// Draft-restore banner — discard the saved draft
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get encounterRestoreDiscard;

  /// Order-tests screen title (composition ⑦)
  ///
  /// In en, this message translates to:
  /// **'Order tests'**
  String get orderTitle;

  /// Order-tests app-bar subtitle — the order attaches to the current encounter
  ///
  /// In en, this message translates to:
  /// **'in this encounter'**
  String get orderSubtitle;

  /// Order form section header — the LOINC test picker + Selected list
  ///
  /// In en, this message translates to:
  /// **'Tests'**
  String get orderSectionTests;

  /// LOINC test search field hint
  ///
  /// In en, this message translates to:
  /// **'Search tests (LOINC)…'**
  String get orderSearchHint;

  /// Header of the persistent multi-select Selected list
  ///
  /// In en, this message translates to:
  /// **'Selected · {count}'**
  String orderSelectedCount(int count);

  /// Chip tag marking a selected test as a named panel (one order)
  ///
  /// In en, this message translates to:
  /// **'panel'**
  String get orderPanelTag;

  /// Tooltip for the remove-from-Selected affordance
  ///
  /// In en, this message translates to:
  /// **'Remove test'**
  String get orderRemoveTest;

  /// Free-text fallback action for an uncatalogued test
  ///
  /// In en, this message translates to:
  /// **'Add \'{query}\' (not listed)'**
  String orderFreeTextAdd(String query);

  /// Helper shown when no test is selected yet
  ///
  /// In en, this message translates to:
  /// **'Search and add the tests to order.'**
  String get orderTestsEmptyHint;

  /// Order form section header — priority
  ///
  /// In en, this message translates to:
  /// **'Priority'**
  String get orderSectionPriority;

  /// Order priority chip — routine
  ///
  /// In en, this message translates to:
  /// **'Routine'**
  String get orderPriorityRoutine;

  /// Order priority chip — urgent
  ///
  /// In en, this message translates to:
  /// **'Urgent'**
  String get orderPriorityUrgent;

  /// Order priority chip — stat / immediate
  ///
  /// In en, this message translates to:
  /// **'STAT'**
  String get orderPriorityStat;

  /// Order form section header — the encrypted clinical reason
  ///
  /// In en, this message translates to:
  /// **'Clinical reason'**
  String get orderSectionReason;

  /// Clinical reason field hint
  ///
  /// In en, this message translates to:
  /// **'Why is this being ordered?'**
  String get orderReasonHint;

  /// DF-46 patient-fulfillable toggle title
  ///
  /// In en, this message translates to:
  /// **'Ask the patient to provide this'**
  String get orderPatientFulfillTitle;

  /// DF-46 patient-fulfillable toggle subtitle
  ///
  /// In en, this message translates to:
  /// **'Shows in their timeline to fulfil'**
  String get orderPatientFulfillSubtitle;

  /// D5-01 order-visibility section title
  ///
  /// In en, this message translates to:
  /// **'Order visibility'**
  String get orderSectionVisibility;

  /// D5-01 global visibility option (any lab)
  ///
  /// In en, this message translates to:
  /// **'All labs'**
  String get orderVisibilityGlobal;

  /// D5-01 named-lab visibility option
  ///
  /// In en, this message translates to:
  /// **'Specific labs'**
  String get orderVisibilityNamed;

  /// D5-01 empty state when no lab facilities exist
  ///
  /// In en, this message translates to:
  /// **'No labs available to target.'**
  String get orderVisibilityNoLabs;

  /// D5-01 named-lab targeting helper text
  ///
  /// In en, this message translates to:
  /// **'Only the labs you choose will see this order.'**
  String get orderVisibilityHint;

  /// Primary CTA — reflects the selected-test count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Place order} =1{Place 1 order} other{Place {count} orders}}'**
  String orderPlaceCta(int count);

  /// Success toast after placing orders (04-UI-SPEC) — global visibility
  ///
  /// In en, this message translates to:
  /// **'Test order placed — any lab can pick it up.'**
  String get orderPlacedToast;

  /// Success toast after placing a Specific-labs (named) order — D5-01
  ///
  /// In en, this message translates to:
  /// **'Test order placed — sent to the labs you chose.'**
  String get orderPlacedNamedToast;

  /// LOINC test search failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t search tests. Check your connection and try again.'**
  String get orderSearchError;

  /// Offline order-write-failure message
  ///
  /// In en, this message translates to:
  /// **'This needs a connection. Nothing was placed — try again when you\'re back online.'**
  String get orderErrorOffline;

  /// Order-on-finalized-encounter error
  ///
  /// In en, this message translates to:
  /// **'This visit is finalized — you can\'t add orders to it. Start a new visit to order more.'**
  String get orderErrorLocked;

  /// Encounter-not-found order error
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find this visit. Reopen the patient\'s record and try again.'**
  String get orderErrorNotFound;

  /// Permission-denied order error
  ///
  /// In en, this message translates to:
  /// **'You don\'t have permission to order tests here.'**
  String get orderErrorPermission;

  /// Generic order-write-failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t place the order right now. Check your connection and try again.'**
  String get orderErrorGeneric;

  /// Point-of-care record action to open the order-tests form
  ///
  /// In en, this message translates to:
  /// **'Order test'**
  String get recordOrderTestCta;

  /// Debug jump-menu entry for the order-tests screen
  ///
  /// In en, this message translates to:
  /// **'Clinician · Order tests'**
  String get debugScreenClinicianOrderTest;

  /// Timeline type label — provider-requested patient-fulfillable orders
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get timelineTypeOrderRequest;

  /// Timeline type label — a medication collected from a pharmacy (D6-21 / migration …0108). Distinct from 'Prescriptions', which is the script that authorised it; one prescription may have several fills (D6-12).
  ///
  /// In en, this message translates to:
  /// **'Dispensed'**
  String get timelineTypeMedicationDispense;

  /// Actionable badge on a patient-fulfillable order row (DF-46)
  ///
  /// In en, this message translates to:
  /// **'Requested by your provider — add the result'**
  String get timelineOrderRequestBadge;

  /// E-prescribe screen title (Plan 04-06, RX-01)
  ///
  /// In en, this message translates to:
  /// **'Prescribe'**
  String get prescribeTitle;

  /// Prescribe form section header — medicine search
  ///
  /// In en, this message translates to:
  /// **'Medicine'**
  String get prescribeSectionMedicine;

  /// Prescribe form section header — structured dosage
  ///
  /// In en, this message translates to:
  /// **'Dosage'**
  String get prescribeSectionDosage;

  /// Prescribe form section header — the allergy-match override gate
  ///
  /// In en, this message translates to:
  /// **'Allergy check'**
  String get prescribeSectionAllergyCheck;

  /// No description provided for @prescribeMarketSource.
  ///
  /// In en, this message translates to:
  /// **'{country} market · {authority}'**
  String prescribeMarketSource(String country, String authority);

  /// No description provided for @prescribeMarketProductDetail.
  ///
  /// In en, this message translates to:
  /// **'Registration {registration} · Catalog {version}'**
  String prescribeMarketProductDetail(String registration, String version);

  /// No description provided for @prescribeMarketUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The verified market catalog is unavailable. The generic formulary remains separate.'**
  String get prescribeMarketUnavailable;

  /// No description provided for @prescribeMarketDispenseUnit.
  ///
  /// In en, this message translates to:
  /// **'Dispense unit'**
  String get prescribeMarketDispenseUnit;

  /// No description provided for @prescribeMarketReview.
  ///
  /// In en, this message translates to:
  /// **'I reviewed this product, strength, formulation, and route of {route}.'**
  String prescribeMarketReview(String route);

  /// No description provided for @prescribeMarketRoute.
  ///
  /// In en, this message translates to:
  /// **'Registered route · {route}'**
  String prescribeMarketRoute(String route);

  /// No description provided for @prescribeMarketSelectionExpired.
  ///
  /// In en, this message translates to:
  /// **'The catalog changed or the product is unavailable. Search again before prescribing.'**
  String get prescribeMarketSelectionExpired;

  /// No description provided for @prescribeMarketSafetyRefusal.
  ///
  /// In en, this message translates to:
  /// **'The safety or route check did not permit this prescription. Review the patient record and product before continuing.'**
  String get prescribeMarketSafetyRefusal;

  /// Medicine search field placeholder
  ///
  /// In en, this message translates to:
  /// **'Search medicines…'**
  String get prescribeSearchHint;

  /// Label for an RxNorm generic search result
  ///
  /// In en, this message translates to:
  /// **'Generic · RxNorm'**
  String get prescribeSourceGeneric;

  /// Label for a local-formulary search result
  ///
  /// In en, this message translates to:
  /// **'Formulary'**
  String get prescribeSourceFormulary;

  /// Free-text fallback action for an uncatalogued medicine
  ///
  /// In en, this message translates to:
  /// **'Add \'{query}\' (not listed)'**
  String prescribeFreeTextAdd(String query);

  /// Remove the selected medicine tooltip
  ///
  /// In en, this message translates to:
  /// **'Remove medicine'**
  String get prescribeRemoveMedicine;

  /// Dose quantity field label
  ///
  /// In en, this message translates to:
  /// **'Dose'**
  String get prescribeDose;

  /// Dose quantity field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. 500'**
  String get prescribeDoseHint;

  /// Dose unit field label
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get prescribeUnit;

  /// Dose unit field hint
  ///
  /// In en, this message translates to:
  /// **'mg'**
  String get prescribeUnitHint;

  /// Route of administration field label
  ///
  /// In en, this message translates to:
  /// **'Route'**
  String get prescribeRoute;

  /// Route field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. oral'**
  String get prescribeRouteHint;

  /// Frequency field label
  ///
  /// In en, this message translates to:
  /// **'Frequency'**
  String get prescribeFrequency;

  /// Frequency field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. BD'**
  String get prescribeFrequencyHint;

  /// Duration in days field label
  ///
  /// In en, this message translates to:
  /// **'Duration (days)'**
  String get prescribeDuration;

  /// Duration field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. 7'**
  String get prescribeDurationHint;

  /// Dispense quantity field label
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get prescribeDispense;

  /// Dispense quantity field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. 14'**
  String get prescribeDispenseHint;

  /// Refills allowed field label
  ///
  /// In en, this message translates to:
  /// **'Refills'**
  String get prescribeRefills;

  /// Refills field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. 0'**
  String get prescribeRefillsHint;

  /// Free-text instructions field label (encrypted)
  ///
  /// In en, this message translates to:
  /// **'Instructions (optional)'**
  String get prescribeInstructions;

  /// Instructions field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. Take one tablet after food'**
  String get prescribeInstructionsHint;

  /// Passive amber allergies banner (D4-26)
  ///
  /// In en, this message translates to:
  /// **'Allergies on file: {allergens}. Check before prescribing.'**
  String prescribeAllergiesOnFile(String allergens);

  /// Active red allergy-match alert (D4-26)
  ///
  /// In en, this message translates to:
  /// **'Allergy risk — this may react with the patient\'s {allergens} allergy. Review before prescribing.'**
  String prescribeAllergyMatch(String allergens);

  /// The recorded-override checkbox label (D4-26)
  ///
  /// In en, this message translates to:
  /// **'I\'ve reviewed the allergy and am prescribing anyway'**
  String get prescribeOverrideAck;

  /// The persisted override reason recorded with the prescription (D4-26)
  ///
  /// In en, this message translates to:
  /// **'Reviewed allergy match ({allergens}) — prescriber judged the benefit outweighs the risk'**
  String prescribeOverrideReason(String allergens);

  /// Primary prescribe CTA
  ///
  /// In en, this message translates to:
  /// **'Prescribe'**
  String get prescribeCta;

  /// Success toast after prescribing
  ///
  /// In en, this message translates to:
  /// **'Prescription created. You can print or share the e-prescription now.'**
  String get prescribeCreatedToast;

  /// Success-toast action to print/share the e-prescription PDF
  ///
  /// In en, this message translates to:
  /// **'Print / Share'**
  String get prescribePrintShare;

  /// Fallback prescriber label on the e-prescription when no name is set
  ///
  /// In en, this message translates to:
  /// **'Prescriber'**
  String get prescribePrescriberFallback;

  /// Medicine search failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t search medicines. Check your connection and try again.'**
  String get prescribeSearchError;

  /// Offline prescribe error
  ///
  /// In en, this message translates to:
  /// **'Prescribing needs a connection. Nothing was saved — try again when you\'re back online.'**
  String get prescribeErrorOffline;

  /// Finalized-encounter prescribe error
  ///
  /// In en, this message translates to:
  /// **'This visit is finalized — you can\'t add prescriptions to it. Start a new visit to prescribe.'**
  String get prescribeErrorLocked;

  /// Missing-encounter prescribe error
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find this visit. Reopen the patient\'s record and try again.'**
  String get prescribeErrorNotFound;

  /// Permission-denied prescribe error
  ///
  /// In en, this message translates to:
  /// **'Prescribing is doctor-only. Ask a doctor on the care team.'**
  String get prescribeErrorPermission;

  /// Generic prescribe error
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create the prescription right now. Check your connection and try again.'**
  String get prescribeErrorGeneric;

  /// The neutral doctor-only permission-denied copy (nurse)
  ///
  /// In en, this message translates to:
  /// **'Prescribing is doctor-only. Ask a doctor on the care team, or order tests / record vitals instead.'**
  String get prescribePermissionDenied;

  /// Prescribe CTA label while the patient's allergy summary is still loading — the button is disabled until allergies are confirmed (D4-26 fail-open fix)
  ///
  /// In en, this message translates to:
  /// **'Checking allergies…'**
  String get prescribeCheckingAllergies;

  /// Passive banner shown while the allergy summary is loading — an honest 'not loaded yet' caution, never 'no known allergies' (D4-26 fail-open fix)
  ///
  /// In en, this message translates to:
  /// **'Checking this patient\'s allergies before prescribing…'**
  String get prescribeAllergyCheckPending;

  /// Blocking error banner when the allergy summary failed to load — Prescribe stays disabled (never fail open, D4-26)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this patient\'s allergies — can\'t safely prescribe.'**
  String get prescribeAllergyCheckFailed;

  /// Retry action on the allergy-load error banner (re-fetches the clinician summary)
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get prescribeAllergyCheckRetry;

  /// Prescribe form section header — the D6-01 pharmacy-visibility target selector
  ///
  /// In en, this message translates to:
  /// **'Send to'**
  String get prescribeSectionVisibility;

  /// Visibility selector — helper line above the scope chips
  ///
  /// In en, this message translates to:
  /// **'Choose where the patient can fill this prescription.'**
  String get prescribeVisibilityHelper;

  /// Visibility scope — global (any pharmacy sees it; the default)
  ///
  /// In en, this message translates to:
  /// **'All pharmacies'**
  String get prescribeVisibilityGlobal;

  /// Visibility scope — targeted (a chosen set of pharmacies)
  ///
  /// In en, this message translates to:
  /// **'Selected pharmacies'**
  String get prescribeVisibilityTargeted;

  /// Visibility scope — named (a single chosen pharmacy)
  ///
  /// In en, this message translates to:
  /// **'One pharmacy'**
  String get prescribeVisibilityNamed;

  /// Visibility selector — the pharmacy list is loading
  ///
  /// In en, this message translates to:
  /// **'Loading pharmacies…'**
  String get prescribeVisibilityLoading;

  /// Visibility selector — no active pharmacies to target
  ///
  /// In en, this message translates to:
  /// **'No pharmacies available yet.'**
  String get prescribeVisibilityEmpty;

  /// Visibility selector — validation shown when a non-global scope has no pharmacy chosen (the CTA is disabled until one is)
  ///
  /// In en, this message translates to:
  /// **'Choose at least one pharmacy.'**
  String get prescribeVisibilityPickPrompt;

  /// Point-of-care record action to open the e-prescribe form (doctor-only)
  ///
  /// In en, this message translates to:
  /// **'Prescribe'**
  String get recordPrescribeCta;

  /// Debug jump-menu entry for the e-prescribe screen
  ///
  /// In en, this message translates to:
  /// **'Clinician · Prescribe'**
  String get debugScreenClinicianPrescribe;

  /// File screen title (composition ⑨) — lists the visit's saved files
  ///
  /// In en, this message translates to:
  /// **'View files'**
  String get uploadTitle;

  /// Category selector label on the upload screen
  ///
  /// In en, this message translates to:
  /// **'What is this?'**
  String get uploadCategoryQuestion;

  /// Upload category chip — report
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get uploadCategoryReport;

  /// Upload category chip — scan/image
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get uploadCategoryScan;

  /// Upload category chip — referral
  ///
  /// In en, this message translates to:
  /// **'Referral'**
  String get uploadCategoryReferral;

  /// Upload category chip — other
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get uploadCategoryOther;

  /// Primary CTA to add a file to the encounter
  ///
  /// In en, this message translates to:
  /// **'Add file (PDF or photo)'**
  String get uploadAddFile;

  /// Source-sheet option — pick a PDF
  ///
  /// In en, this message translates to:
  /// **'PDF document'**
  String get uploadSourcePdf;

  /// Source-sheet option — capture a photo
  ///
  /// In en, this message translates to:
  /// **'Photo — camera'**
  String get uploadSourceCamera;

  /// Source-sheet option — pick a photo from the gallery
  ///
  /// In en, this message translates to:
  /// **'Photo — gallery'**
  String get uploadSourceGallery;

  /// Section header above the unified attachments list
  ///
  /// In en, this message translates to:
  /// **'Files on this visit · {count}'**
  String uploadOnEncounter(int count);

  /// Done-row metadata suffix — the patient sees it immediately (D4-30)
  ///
  /// In en, this message translates to:
  /// **'patient can see it'**
  String get uploadStatusPatientCanSee;

  /// In-flight status while an image is compressing
  ///
  /// In en, this message translates to:
  /// **'Compressing…'**
  String get uploadStatusCompressing;

  /// Done-row metadata for a compressed image
  ///
  /// In en, this message translates to:
  /// **'compressed {size}'**
  String uploadStatusCompressed(String size);

  /// In-flight status while a file is uploading
  ///
  /// In en, this message translates to:
  /// **'Uploading · {size}'**
  String uploadStatusUploading(String size);

  /// Failed-row metadata line
  ///
  /// In en, this message translates to:
  /// **'Upload failed — tap retry'**
  String get uploadStatusFailed;

  /// Retry a failed upload
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get uploadRetry;

  /// Empty state on the View-files screen
  ///
  /// In en, this message translates to:
  /// **'No files on this visit yet. Add a report, scan or referral above.'**
  String get uploadEmpty;

  /// File-too-large reject copy (04-UI-SPEC)
  ///
  /// In en, this message translates to:
  /// **'That file is over 10 MB. Choose a smaller file, or a photo (we compress those for you).'**
  String get uploadErrorTooLarge;

  /// Offline upload-failure message
  ///
  /// In en, this message translates to:
  /// **'Uploading needs a connection. Try again when you\'re back online.'**
  String get uploadErrorOffline;

  /// Upload on a finalized encounter
  ///
  /// In en, this message translates to:
  /// **'This visit is finalized — you can\'t add files to it now.'**
  String get uploadErrorLocked;

  /// Upload consent/permission-denied message
  ///
  /// In en, this message translates to:
  /// **'You don\'t have access to upload for this patient.'**
  String get uploadErrorPermission;

  /// Server-integrity (path/reservation/object) rejection
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t verify this upload. Please try again.'**
  String get uploadErrorIntegrity;

  /// Generic upload-failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t upload this file. Check your connection and try again.'**
  String get uploadErrorGeneric;

  /// Single acknowledge action on the exact-duplicate info dialog
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get uploadDialogOk;

  /// Title — the picked file matches an existing one in name AND content
  ///
  /// In en, this message translates to:
  /// **'Already uploaded'**
  String get uploadDuplicateExactTitle;

  /// Body — exact duplicate (same name + same content); no upload happens
  ///
  /// In en, this message translates to:
  /// **'This file has already been uploaded to this visit.'**
  String get uploadDuplicateExactBody;

  /// Title — same content as an existing file but a different name
  ///
  /// In en, this message translates to:
  /// **'Same file, new name'**
  String get uploadDuplicateContentTitle;

  /// Body — content duplicate; names the existing file and asks whether to add a second copy
  ///
  /// In en, this message translates to:
  /// **'This file is already on this visit as ‘{existingName}’. Do you still want to add it?'**
  String uploadDuplicateContentBody(String existingName);

  /// Confirm action — upload a deliberate second copy of the same content
  ///
  /// In en, this message translates to:
  /// **'Add anyway'**
  String get uploadDuplicateAddAnyway;

  /// Title — same file name as an existing file but different content
  ///
  /// In en, this message translates to:
  /// **'Name already used'**
  String get uploadDuplicateNameTitle;

  /// Body — name collision; prompts to rename before uploading
  ///
  /// In en, this message translates to:
  /// **'A file named ‘{name}’ already exists on this visit. Please rename it first.'**
  String uploadDuplicateNameBody(String name);

  /// Action — open the rename dialog for a name-collision file
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get uploadRename;

  /// Title of the rename dialog
  ///
  /// In en, this message translates to:
  /// **'Rename file'**
  String get uploadRenameTitle;

  /// Text-field label in the rename dialog
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get uploadRenameLabel;

  /// Relative add-time tag on a file row when it was added under a minute ago (DF-58)
  ///
  /// In en, this message translates to:
  /// **'added now'**
  String get uploadAddedNow;

  /// Relative add-time tag — N minutes ago (DF-58)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{added 1 minute ago} other{added {count} minutes ago}}'**
  String uploadAddedMinutes(int count);

  /// Relative add-time tag — N hours ago (DF-58)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{added 1 hour ago} other{added {count} hours ago}}'**
  String uploadAddedHours(int count);

  /// Relative add-time tag — N days ago (DF-58)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{added 1 day ago} other{added {count} days ago}}'**
  String uploadAddedDays(int count);

  /// Absolute add-time revealed when the relative tag is tapped, e.g. 'Added 9 Jul 2026, 8:17 AM' (DF-58)
  ///
  /// In en, this message translates to:
  /// **'Added {dateTime}'**
  String uploadAddedExact(String dateTime);

  /// Point-of-care record action to open the visit's files surface
  ///
  /// In en, this message translates to:
  /// **'View files'**
  String get recordUploadFileCta;

  /// Debug jump-menu entry for the View-files screen
  ///
  /// In en, this message translates to:
  /// **'Clinician · View files'**
  String get debugScreenClinicianUpload;

  /// Success toast after setting/changing a patient photo (D4-09)
  ///
  /// In en, this message translates to:
  /// **'Photo updated.'**
  String get photoUpdated;

  /// Accessibility label for the tappable patient-photo avatar
  ///
  /// In en, this message translates to:
  /// **'Change photo'**
  String get photoChange;

  /// Photo source-sheet option — capture with the camera
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get photoSourceCamera;

  /// Photo source-sheet option — pick from the gallery
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get photoSourceGallery;

  /// Photo set permission-denied message
  ///
  /// In en, this message translates to:
  /// **'You don\'t have access to set this patient\'s photo.'**
  String get photoErrorPermission;

  /// Generic photo-update failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update the photo. Check your connection and try again.'**
  String get photoErrorGeneric;

  /// Worklist home primary CTA title (D4-02) — opens the lookup
  ///
  /// In en, this message translates to:
  /// **'Find patient'**
  String get worklistFindPatientTitle;

  /// Worklist Find-patient CTA subtitle
  ///
  /// In en, this message translates to:
  /// **'Scan health card or enter CNIC'**
  String get worklistFindPatientSubtitle;

  /// Worklist stat tile — how many DISTINCT patients this clinician has an ENCOUNTER for in the clinic-local (Asia/Karachi) calendar day (api_get_clinician_worklist → counts.today_patients, migration …0072). It is NOT the day's booked appointments: the 'Today's appointments' section directly above is the day's PLAN, this tile is the day's WORK. It read 'Today's patients' until 07-UAT F10, where a clinician saw 'Today's patients: 0' above three booked appointments and reasonably read the number as wrong when it was the label that was.
  ///
  /// In en, this message translates to:
  /// **'Seen today'**
  String get worklistStatTodayPatients;

  /// Worklist stat tile — open orders count
  ///
  /// In en, this message translates to:
  /// **'Open orders'**
  String get worklistStatOpenOrders;

  /// Worklist stat tile — draft encounters count
  ///
  /// In en, this message translates to:
  /// **'Draft encounters'**
  String get worklistStatDrafts;

  /// Worklist triage strip header (composition ①)
  ///
  /// In en, this message translates to:
  /// **'Needs attention'**
  String get worklistNeedsAttention;

  /// Worklist section header — the patients this clinician has DOCUMENTED an encounter for in the clinic-local day (the same set the 'Seen today' stat counts). Same 07-UAT F10 relabel as worklistStatTodayPatients: it sits directly under 'Today's appointments', so 'Today's patients' read as the booked list.
  ///
  /// In en, this message translates to:
  /// **'Patients seen today'**
  String get worklistSectionTodayPatients;

  /// Worklist section header — my open orders list
  ///
  /// In en, this message translates to:
  /// **'My open orders'**
  String get worklistSectionOpenOrders;

  /// Worklist empty-state heading, and the inline empty for the 'Patients seen today' section. Says SEEN, not scheduled — a clinician with a full appointment book but no encounters yet is in exactly this state (07-UAT F10).
  ///
  /// In en, this message translates to:
  /// **'No patients seen yet today'**
  String get worklistEmptyTitle;

  /// Worklist empty-state body — the same seen-vs-scheduled distinction as worklistEmptyTitle (07-UAT F10)
  ///
  /// In en, this message translates to:
  /// **'Scan a patient\'s health card or enter a CNIC to start. Patients you see today and your open orders will show here.'**
  String get worklistEmptyBody;

  /// Worklist empty — no open orders
  ///
  /// In en, this message translates to:
  /// **'No open orders.'**
  String get worklistOrdersEmpty;

  /// Worklist empty — no draft encounters
  ///
  /// In en, this message translates to:
  /// **'No draft encounters — start one from a patient\'s record.'**
  String get worklistDraftsEmpty;

  /// Worklist error-state heading
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your worklist'**
  String get worklistErrorTitle;

  /// Worklist error-state body
  ///
  /// In en, this message translates to:
  /// **'Check your connection and tap Retry.'**
  String get worklistErrorBody;

  /// Worklist error-state retry button
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get worklistRetry;

  /// Worklist load failure message (passed to the RPC for a localized retry)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your worklist. Check your connection and tap Retry.'**
  String get worklistLoadError;

  /// Needs-attention resume-draft row title
  ///
  /// In en, this message translates to:
  /// **'Resume: {name}'**
  String worklistDraftResume(String name);

  /// Draft encounter row metadata — started time
  ///
  /// In en, this message translates to:
  /// **'Draft encounter · started {time}'**
  String worklistDraftStarted(String time);

  /// Draft encounter lifecycle chip label
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get worklistDraftChip;

  /// Open order row metadata — placed time + awaiting lab
  ///
  /// In en, this message translates to:
  /// **'Placed {time} · awaiting lab'**
  String worklistOrderPlaced(String time);

  /// Open order row metadata — a patient-fulfillable (DF-46) order
  ///
  /// In en, this message translates to:
  /// **'Patient to provide · placed {time}'**
  String worklistOrderPatientToProvide(String time);

  /// Today's-patient row — last seen time
  ///
  /// In en, this message translates to:
  /// **'last seen {time}'**
  String worklistPatientLastSeen(String time);

  /// Today's-patient row — first seen today (no prior time)
  ///
  /// In en, this message translates to:
  /// **'new today'**
  String get worklistPatientNewToday;

  /// Open order row — cancel action tooltip / label
  ///
  /// In en, this message translates to:
  /// **'Cancel order'**
  String get worklistCancelOrderTooltip;

  /// Cancel-order confirm dialog title (UI-SPEC destructive)
  ///
  /// In en, this message translates to:
  /// **'Cancel this order?'**
  String get worklistCancelDialogTitle;

  /// Cancel-order confirm dialog body
  ///
  /// In en, this message translates to:
  /// **'{test} will no longer be available for a lab to fulfil. This is recorded on the encounter.'**
  String worklistCancelDialogBody(String test);

  /// Cancel-order confirm dialog destructive button
  ///
  /// In en, this message translates to:
  /// **'Cancel order'**
  String get worklistCancelConfirm;

  /// Cancel-order confirm dialog safe-default button
  ///
  /// In en, this message translates to:
  /// **'Keep order'**
  String get worklistCancelKeep;

  /// Cancel-order failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t cancel this order. Check your connection and try again.'**
  String get worklistCancelError;

  /// Cancel-order success snackbar
  ///
  /// In en, this message translates to:
  /// **'Order cancelled.'**
  String get worklistCancelSuccess;

  /// Glass-Sky header acting-facility chip
  ///
  /// In en, this message translates to:
  /// **'{facility}'**
  String worklistFacilityChip(String facility);

  /// Record-sharing section title (patient Settings, D4-13)
  ///
  /// In en, this message translates to:
  /// **'Record sharing'**
  String get recordSharingSectionTitle;

  /// Record-sharing row subtitle in the Settings hub
  ///
  /// In en, this message translates to:
  /// **'Choose what providers can see'**
  String get recordSharingSettingsSubtitle;

  /// Record-sharing screen intro line
  ///
  /// In en, this message translates to:
  /// **'Set your default for what providers can see. You can hide or share individual records anytime.'**
  String get recordSharingIntro;

  /// Private posture option-card title
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get recordSharingPrivateTitle;

  /// Badge on the recommended (Private) posture
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get recordSharingRecommendedBadge;

  /// Private posture description (comp ⑩)
  ///
  /// In en, this message translates to:
  /// **'Providers see only what you\'ve granted and the current visit. Everything else stays hidden.'**
  String get recordSharingPrivateDescription;

  /// Open posture option-card title
  ///
  /// In en, this message translates to:
  /// **'Open to my providers'**
  String get recordSharingOpenTitle;

  /// Open posture description (comp ⑩)
  ///
  /// In en, this message translates to:
  /// **'A provider treating you can see your whole record. You can hide any single item.'**
  String get recordSharingOpenDescription;

  /// Vault-hidden-in-both row title (comp ⑩)
  ///
  /// In en, this message translates to:
  /// **'Vault stays hidden in both'**
  String get recordSharingVaultRowTitle;

  /// Vault-hidden-in-both row subtitle
  ///
  /// In en, this message translates to:
  /// **'You reveal items individually'**
  String get recordSharingVaultRowSubtitle;

  /// Posture change success snackbar
  ///
  /// In en, this message translates to:
  /// **'Saved.'**
  String get recordSharingSaved;

  /// Record-sharing step-up dialog title
  ///
  /// In en, this message translates to:
  /// **'Confirm it\'s you'**
  String get recordSharingStepUpTitle;

  /// Record-sharing step-up dialog reason
  ///
  /// In en, this message translates to:
  /// **'Changing who can see your record is a sensitive change. Enter your password to confirm.'**
  String get recordSharingStepUpReason;

  /// Step-up rejected message (posture reverted)
  ///
  /// In en, this message translates to:
  /// **'That password didn\'t match. Your record sharing wasn\'t changed.'**
  String get recordSharingStepUpFailed;

  /// Generic record-sharing failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update record sharing. Please try again.'**
  String get recordSharingError;

  /// Record-sharing offline message
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Connect to change record sharing.'**
  String get recordSharingOffline;

  /// Per-item hide action label (Open posture)
  ///
  /// In en, this message translates to:
  /// **'Hide from providers'**
  String get perItemHideCta;

  /// Per-item reveal action label (Vault item)
  ///
  /// In en, this message translates to:
  /// **'Share with my provider'**
  String get perItemRevealCta;

  /// Per-item hide confirm dialog title
  ///
  /// In en, this message translates to:
  /// **'Hide from providers?'**
  String get perItemHideConfirmTitle;

  /// Per-item hide confirm dialog body (care-safety caution)
  ///
  /// In en, this message translates to:
  /// **'Providers treating you won\'t see this until you share it again. Your care may be affected if you hide something relevant.'**
  String get perItemHideConfirmBody;

  /// Per-item hide confirm destructive button
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get perItemHideConfirmAction;

  /// Per-item hide confirm safe-default button
  ///
  /// In en, this message translates to:
  /// **'Keep visible'**
  String get perItemHideConfirmKeep;

  /// Per-item hidden success snackbar
  ///
  /// In en, this message translates to:
  /// **'Hidden. Providers can no longer see this unless you share it again.'**
  String get perItemHiddenToast;

  /// Per-item revealed success snackbar
  ///
  /// In en, this message translates to:
  /// **'Shared. Your provider can see this record for this visit.'**
  String get perItemRevealedToast;

  /// Per-item hide/reveal not-found message
  ///
  /// In en, this message translates to:
  /// **'This record is no longer available.'**
  String get perItemNotFound;

  /// Per-item hide/reveal generic failure message
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update. Please try again.'**
  String get perItemError;

  /// Debug jump-menu label for the Record-sharing section
  ///
  /// In en, this message translates to:
  /// **'Record sharing (Private/Open)'**
  String get debugScreenRecordSharing;

  /// Care-thread / visit-detail app-bar title (Plan 04-11)
  ///
  /// In en, this message translates to:
  /// **'Care thread'**
  String get careThreadTitle;

  /// Care-thread app-bar title when the anchor visit's date is known
  ///
  /// In en, this message translates to:
  /// **'Visit · {date}'**
  String careThreadVisitTitle(String date);

  /// Care-thread section header on the visit detail
  ///
  /// In en, this message translates to:
  /// **'Care thread'**
  String get careThreadSectionHeader;

  /// Care-thread 'after' group header (later same-topic items)
  ///
  /// In en, this message translates to:
  /// **'After'**
  String get careThreadLaterHeader;

  /// Care-thread 'before' group header (earlier same-topic items)
  ///
  /// In en, this message translates to:
  /// **'Before'**
  String get careThreadEarlierHeader;

  /// Type label on the highlighted current visit card
  ///
  /// In en, this message translates to:
  /// **'This visit'**
  String get careThreadCurrentLabel;

  /// Care-thread card type label for an encounter
  ///
  /// In en, this message translates to:
  /// **'Visit'**
  String get careThreadTypeVisit;

  /// Care-thread card type label for a follow-up encounter
  ///
  /// In en, this message translates to:
  /// **'Follow-up visit'**
  String get careThreadTypeFollowUp;

  /// Care-thread card type label for a medication request / refill
  ///
  /// In en, this message translates to:
  /// **'Prescription'**
  String get careThreadTypePrescription;

  /// Care-thread card type label for a service request / order
  ///
  /// In en, this message translates to:
  /// **'Ordered test'**
  String get careThreadTypeOrder;

  /// Care-thread card type label for a diagnostic report / result
  ///
  /// In en, this message translates to:
  /// **'Result'**
  String get careThreadTypeResult;

  /// Care-thread empty state (04-UI-SPEC section 11)
  ///
  /// In en, this message translates to:
  /// **'Nothing linked yet. Follow-ups, refills, and ordered tests from this visit will appear here.'**
  String get careThreadEmpty;

  /// Care-thread load error copy
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this care thread. Check your connection and tap Retry.'**
  String get careThreadLoadError;

  /// Care-thread error Retry button
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get careThreadRetry;

  /// Care-thread affordance to open/name an episode
  ///
  /// In en, this message translates to:
  /// **'Name this episode'**
  String get careThreadNameEpisode;

  /// Name-this-episode text field hint
  ///
  /// In en, this message translates to:
  /// **'e.g. Hypertension management'**
  String get careThreadNameEpisodeHint;

  /// Name-this-episode dialog save button
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get careThreadNameEpisodeSave;

  /// Care-thread dialog cancel button
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get careThreadCancel;

  /// Care-thread action: document a follow-up visit threaded to this visit
  ///
  /// In en, this message translates to:
  /// **'Book a follow-up'**
  String get careThreadBookFollowUp;

  /// Care-thread action: order a test from this visit
  ///
  /// In en, this message translates to:
  /// **'Order a test'**
  String get careThreadOrderTest;

  /// Care-thread per-prescription action: refill from this visit
  ///
  /// In en, this message translates to:
  /// **'Refill'**
  String get careThreadRefill;

  /// Care-thread name-episode success snackbar
  ///
  /// In en, this message translates to:
  /// **'Episode saved.'**
  String get careThreadEpisodeStarted;

  /// Care-thread action (episode/follow-up) failure snackbar
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t do that right now. Check your connection and try again.'**
  String get careThreadActionError;

  /// Debug jump-menu label for the care-thread visit detail
  ///
  /// In en, this message translates to:
  /// **'Care thread (visit detail)'**
  String get debugScreenCareThread;

  /// Appointment status chip (D7-17) — confirmed and upcoming
  ///
  /// In en, this message translates to:
  /// **'Booked'**
  String get appointmentStatusBooked;

  /// Appointment status chip (D7-17) — the patient is here, waiting
  ///
  /// In en, this message translates to:
  /// **'Arrived'**
  String get appointmentStatusArrived;

  /// Appointment status chip (D7-17) — the visit is finished
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get appointmentStatusFulfilled;

  /// Appointment status chip (D7-17) — cancelled by patient or staff
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get appointmentStatusCancelled;

  /// Appointment status chip (D7-17) — staff recorded non-attendance
  ///
  /// In en, this message translates to:
  /// **'No-show'**
  String get appointmentStatusNoshow;

  /// Appointment status chip (D7-17) — a staff-proposed time the patient has not confirmed
  ///
  /// In en, this message translates to:
  /// **'Awaiting confirmation'**
  String get appointmentStatusPending;

  /// Appointment status chip (D7-17) — no confirmed time; wants the next opening
  ///
  /// In en, this message translates to:
  /// **'Waitlisted'**
  String get appointmentStatusWaitlist;

  /// Appointment marker chip (D7-05) — booked past the practitioner's normal capacity
  ///
  /// In en, this message translates to:
  /// **'Overbooked'**
  String get appointmentMarkerOverbooked;

  /// Appointment marker chip (D7-01b) — the day carries an availability override
  ///
  /// In en, this message translates to:
  /// **'Hours changed'**
  String get appointmentMarkerHoursChanged;

  /// Appointment marker (D7-08) — this appointment was booked for a dependent, not the account holder
  ///
  /// In en, this message translates to:
  /// **'For {name}'**
  String appointmentMarkerForDependent(String name);

  /// Appointment marker (D7-08) when the dependent's name is not available to this surface
  ///
  /// In en, this message translates to:
  /// **'For a dependent'**
  String get appointmentMarkerForDependentGeneric;

  /// Appointment marker (D7-16) — this appointment replaced an earlier one
  ///
  /// In en, this message translates to:
  /// **'Moved from {when}'**
  String appointmentMarkerMovedFrom(String when);

  /// Appointment marker (D7-16) when the previous time is not available to this surface
  ///
  /// In en, this message translates to:
  /// **'Moved from an earlier time'**
  String get appointmentMarkerMovedFromGeneric;

  /// Appointment marker (D7-16) — this appointment was superseded by a later one
  ///
  /// In en, this message translates to:
  /// **'Moved to {when}'**
  String appointmentMarkerMovedTo(String when);

  /// Appointment marker (D7-16) when the replacement time is not available to this surface
  ///
  /// In en, this message translates to:
  /// **'Moved to a new time'**
  String get appointmentMarkerMovedToGeneric;

  /// D7-10 label above the specialty multi-select on the doctor registration and admin approval surfaces
  ///
  /// In en, this message translates to:
  /// **'Specialties'**
  String get specialtyFieldLabel;

  /// Helper line under the specialty label. Explains that specialty is mandatory, multi-valued, and that the first pick becomes the primary
  ///
  /// In en, this message translates to:
  /// **'Choose at least one. Add every specialty you practise — the first one you pick is shown to patients first.'**
  String get specialtyFieldHelper;

  /// Label on the specialty picker search field
  ///
  /// In en, this message translates to:
  /// **'Search specialties'**
  String get specialtySearchLabel;

  /// Placeholder showing that the search matches patient-facing aliases, not just the regulated names
  ///
  /// In en, this message translates to:
  /// **'e.g. child specialist, ENT, skin'**
  String get specialtySearchHint;

  /// Sub-line under a specialty row showing the patient-facing alias (D7-40 — the PMDC list is a training list, so the alias is often the recognisable term)
  ///
  /// In en, this message translates to:
  /// **'also called {alias}'**
  String specialtyAlsoCalled(String alias);

  /// Marker on a basic-science specialty: a doctor may hold it, but patients cannot book it
  ///
  /// In en, this message translates to:
  /// **'Not bookable'**
  String get specialtyNotBookable;

  /// Empty state in the specialty picker
  ///
  /// In en, this message translates to:
  /// **'No specialty matches “{query}”.'**
  String specialtyNoMatch(String query);

  /// Shown when the specialty list is truncated
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more match — keep typing to narrow it} other{{count} more matches — keep typing to narrow them}}'**
  String specialtyMoreResults(int count);

  /// Tooltip on the star of the chip already marked primary
  ///
  /// In en, this message translates to:
  /// **'Primary specialty'**
  String get specialtyPrimaryLabel;

  /// Tooltip on the star of a non-primary selected specialty chip
  ///
  /// In en, this message translates to:
  /// **'Make this the primary specialty'**
  String get specialtyMakePrimary;

  /// Label of the selected-specialty chip that is marked primary
  ///
  /// In en, this message translates to:
  /// **'{specialty} (primary)'**
  String specialtyPrimaryChip(String specialty);

  /// Delete-button tooltip on a selected specialty chip
  ///
  /// In en, this message translates to:
  /// **'Remove {specialty}'**
  String specialtyRemove(String specialty);

  /// Error state of the specialty picker
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load the specialty list. Check your connection and tap Retry.'**
  String get specialtyCatalogError;

  /// Retry action on the specialty picker error state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get specialtyRetry;

  /// Validation message when a doctor submits registration or an admin approves a doctor without picking a specialty
  ///
  /// In en, this message translates to:
  /// **'Choose at least one specialty.'**
  String get specialtyRequired;

  /// Label above the specialties a doctor declared at sign-up, shown on the admin approval card
  ///
  /// In en, this message translates to:
  /// **'Specialties requested'**
  String get adminRequestedSpecialties;

  /// Makes clear the requested specialties are the applicant’s claim, not a verified fact
  ///
  /// In en, this message translates to:
  /// **'Declared by the applicant at sign-up — confirm or change before approving.'**
  String get adminRequestedSpecialtiesNote;

  /// Label above the specialties currently recorded for this practitioner
  ///
  /// In en, this message translates to:
  /// **'Specialties on record'**
  String get adminRecordedSpecialties;

  /// Confirmation after an admin records a doctor’s specialties
  ///
  /// In en, this message translates to:
  /// **'Specialties saved.'**
  String get adminSpecialtiesSaved;

  /// Shown when approve-with-role succeeded but the specialty write failed — an honest partial-success message rather than a blanket error
  ///
  /// In en, this message translates to:
  /// **'Approved, but the specialties couldn’t be saved. Open this user again to retry.'**
  String get adminSpecialtiesFailed;

  /// Patient bottom-nav destination 2 of 5 — the appointments tab (D7-29)
  ///
  /// In en, this message translates to:
  /// **'Visits'**
  String get navAppointments;

  /// Title of the patient appointments tab
  ///
  /// In en, this message translates to:
  /// **'Appointments'**
  String get appointmentsTitle;

  /// Filter chip — appointments still ahead (the default rail)
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get appointmentsFilterUpcoming;

  /// Filter chip — appointments whose time has gone by
  ///
  /// In en, this message translates to:
  /// **'Past'**
  String get appointmentsFilterPast;

  /// Filter chip — cancelled and no-show appointments
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get appointmentsFilterCancelled;

  /// Header of the pinned strip shown while an appointment's window contains the current time
  ///
  /// In en, this message translates to:
  /// **'Happening now'**
  String get appointmentsHappeningNow;

  /// Action on the Happening-now strip — opens that appointment's detail
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get appointmentsHappeningNowOpen;

  /// The one primary CTA of the appointments tab
  ///
  /// In en, this message translates to:
  /// **'Book appointment'**
  String get appointmentsBookCta;

  /// Empty state heading — the Upcoming rail has no rows
  ///
  /// In en, this message translates to:
  /// **'No upcoming appointments'**
  String get appointmentsEmptyUpcomingTitle;

  /// Empty state body for the Upcoming rail
  ///
  /// In en, this message translates to:
  /// **'Book one with a doctor, clinic or specialty — it takes a minute.'**
  String get appointmentsEmptyUpcomingBody;

  /// Empty state for the Past rail — distinct from Upcoming and Cancelled (M-007)
  ///
  /// In en, this message translates to:
  /// **'No past appointments yet.'**
  String get appointmentsEmptyPast;

  /// Empty state for the Cancelled rail — distinct from Upcoming and Past (M-007)
  ///
  /// In en, this message translates to:
  /// **'No cancelled appointments.'**
  String get appointmentsEmptyCancelled;

  /// Error state heading on the appointments tab
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load your appointments'**
  String get appointmentsErrorTitle;

  /// Error state body when there is NO previously loaded list to fall back on
  ///
  /// In en, this message translates to:
  /// **'Check your connection and tap Retry.'**
  String get appointmentsErrorBody;

  /// Offline banner on the patient appointments tab and the booking flow (07-UI-SPEC Copywriting Contract, surfaces 1/3/4). Says what STILL works before what does not — the house form shared with labResultOfflineError and pharmacyDispenseErrorOffline. Shown only when the failure is a transport failure (AppointmentErrorKind.offline / AvailabilityException.isOffline), never for a server refusal
  ///
  /// In en, this message translates to:
  /// **'You’re offline — you can see your saved appointments, but booking and cancelling need a connection.'**
  String get appointmentsOfflineBanner;

  /// Offline banner on the provider schedule (07-UI-SPEC Copywriting Contract, surface 10). Provider-side counterpart of appointmentsOfflineBanner
  ///
  /// In en, this message translates to:
  /// **'You’re offline — you can see today’s schedule, but changes need a connection.'**
  String get scheduleOfflineBanner;

  /// Shown when a pull-to-refresh fails while a previously loaded list is still on screen. One key rather than two composed at runtime — the composed form would be untranslatable (UI-CONVENTIONS §3.3). Said only when a list really is still there
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load your appointments. Showing the last-loaded list.'**
  String get appointmentsRefreshFailed;

  /// Retry action on the appointments error state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get appointmentsRetry;

  /// Action on a cancelled or past appointment — start a fresh booking
  ///
  /// In en, this message translates to:
  /// **'Book again'**
  String get appointmentsBookAgain;

  /// Row title for a waitlist appointment, which carries a wanted day but no confirmed time
  ///
  /// In en, this message translates to:
  /// **'Waitlisted — no time yet'**
  String get appointmentsWaitlistNoTime;

  /// Sub-line on a waitlist row naming the day the patient asked for
  ///
  /// In en, this message translates to:
  /// **'For {date}'**
  String appointmentsWaitlistFor(String date);

  /// Day-group header for rows that carry no start time (waitlist)
  ///
  /// In en, this message translates to:
  /// **'No time yet'**
  String get appointmentsNoTimeGroup;

  /// Shown when someone other than the patient created the appointment. Deliberately does not name the staff member — no shipped read path discloses their name to a patient (DF-111)
  ///
  /// In en, this message translates to:
  /// **'Booked by clinic staff'**
  String get appointmentsBookedByStaff;

  /// DF-136 — the STAFF rail's booking provenance line, shown to a clinician when the patient booked the appointment themselves. Its counterpart is appointmentsBookedByStaff, reused unchanged for the other direction. Neither is rendered when provenance is unknown (booked_by_self null), because 'we don't know' and 'staff booked it' are different statements
  ///
  /// In en, this message translates to:
  /// **'Booked by the patient'**
  String get appointmentsBookedByPatient;

  /// Screen-reader label for an appointment row — time and status are announced together so status is never colour-only
  ///
  /// In en, this message translates to:
  /// **'Appointment, {when}, {status}'**
  String appointmentsRowSemantic(String when, String status);

  /// Composes a rendered date and a rendered time. Both parts come from intl DateFormat — never hand-formatted (UI-CONVENTIONS §3.3)
  ///
  /// In en, this message translates to:
  /// **'{date} · {time}'**
  String appointmentDateTime(String date, String time);

  /// A time range inside one half-day: the AM/PM marker appears once, on the end (9:00–9:20 AM)
  ///
  /// In en, this message translates to:
  /// **'{start}–{end}'**
  String appointmentTimeRange(String start, String end);

  /// A time range that crosses noon or midnight: both ends carry their own marker (11:40 AM – 12:00 PM)
  ///
  /// In en, this message translates to:
  /// **'{start} – {end}'**
  String appointmentTimeRangeCrossing(String start, String end);

  /// Appends the clinic's short zone label to a time, shown ONLY when the phone would render a different clock
  ///
  /// In en, this message translates to:
  /// **'{time} {zone}'**
  String appointmentTimeWithZone(String time, String zone);

  /// Day-group header when the appointment falls on today in the CLINIC's calendar, never the phone's
  ///
  /// In en, this message translates to:
  /// **'Today · {date}'**
  String appointmentDayHeaderToday(String date);

  /// Day-group header when the appointment falls on tomorrow in the clinic's calendar
  ///
  /// In en, this message translates to:
  /// **'Tomorrow · {date}'**
  String appointmentDayHeaderTomorrow(String date);

  /// One-line note on the appointment detail when the device zone differs from the appointment's own zone
  ///
  /// In en, this message translates to:
  /// **'Shown in the clinic’s time ({zone}). Your phone is on a different time zone.'**
  String appointmentCrossZoneNote(String zone);

  /// Label above the appointment's short purpose text on the detail screen
  ///
  /// In en, this message translates to:
  /// **'Purpose'**
  String get appointmentPurposeLabel;

  /// Caption above the patient's name on the STAFF appointment detail rail (DF-114). Never shown on the patient's own rail.
  ///
  /// In en, this message translates to:
  /// **'Patient'**
  String get appointmentPatientLabel;

  /// Tooltip on the provider schedule row caret when the action panel is COLLAPSED. Rendered only when the appointment actually has an available action (LifecycleActions.hasActionsFor).
  ///
  /// In en, this message translates to:
  /// **'Show actions'**
  String get scheduleRowShowActions;

  /// Tooltip on the provider schedule row caret when the action panel is EXPANDED.
  ///
  /// In en, this message translates to:
  /// **'Hide actions'**
  String get scheduleRowHideActions;

  /// Link at the foot of the expanded provider schedule row, opening the full appointment detail (UI-SPEC surface 8) -- the proxy For-whom line, the booked-by line, the reschedule chain and the cross-zone note, none of which fit in a list row.
  ///
  /// In en, this message translates to:
  /// **'View details'**
  String get scheduleRowViewDetails;

  /// Screen-reader label for one provider schedule row once the patient name is known (DF-114): the patient followed by the appointment time.
  ///
  /// In en, this message translates to:
  /// **'{name}, {time}'**
  String scheduleRowPatient(String name, String time);

  /// The minimal builder standing at /patient/appointments/book until plan 07-12 swaps in the real booking screen. It exists so the Home quick action and the tab CTA are never a dead tap; the copy says exactly what is and is not built rather than teasing 'coming soon'
  ///
  /// In en, this message translates to:
  /// **'Booking isn’t built yet — it arrives with the rest of this release. You can still see and manage the appointments you already have.'**
  String get appointmentsBookPlaceholder;

  /// App-bar title on the appointment detail when the row carries no time (a waitlist request), where the date would normally go
  ///
  /// In en, this message translates to:
  /// **'Appointment'**
  String get appointmentDetailTitleFallback;

  /// Patient action-rail button — move this appointment to a new time
  ///
  /// In en, this message translates to:
  /// **'Reschedule'**
  String get appointmentDetailReschedule;

  /// Patient action-rail button — cancel this appointment (destructive, errorRed label)
  ///
  /// In en, this message translates to:
  /// **'Cancel appointment'**
  String get appointmentDetailCancel;

  /// Error state heading on the appointment detail. Covers BOTH a missing row and one the caller may not read — the RPC deliberately refuses both identically so appointment ids cannot be probed for existence
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open this appointment'**
  String get appointmentDetailErrorTitle;

  /// Error state body on the appointment detail
  ///
  /// In en, this message translates to:
  /// **'Check your connection and tap Retry.'**
  String get appointmentDetailErrorBody;

  /// Title of the destructive cancel confirmation sheet
  ///
  /// In en, this message translates to:
  /// **'Cancel this appointment?'**
  String get appointmentCancelConfirmTitle;

  /// Body of the cancel confirmation. States what is lost and that it is recoverable, so the choice is informed
  ///
  /// In en, this message translates to:
  /// **'{when} will be cancelled and the time goes back to other patients. You can book again any time.'**
  String appointmentCancelConfirmBody(String when);

  /// The destructive confirm button on the cancel sheet
  ///
  /// In en, this message translates to:
  /// **'Cancel appointment'**
  String get appointmentCancelConfirmConfirm;

  /// The SAFE dismissal on the cancel sheet. Explicit on purpose — never 'Cancel' or 'OK', which on this screen would name both choices at once
  ///
  /// In en, this message translates to:
  /// **'Keep it'**
  String get appointmentCancelConfirmDismiss;

  /// Confirmation after a successful cancel
  ///
  /// In en, this message translates to:
  /// **'Appointment cancelled. The time is available to other patients again.'**
  String get appointmentCancelSuccess;

  /// Shown when the server returns a typed not_cancellable refusal (the row was already cancelled, completed or otherwise advanced). A refusal is a RESULT, not an error, and must never be a silent no-op
  ///
  /// In en, this message translates to:
  /// **'This appointment can no longer be cancelled — it has already moved on. Pull down to refresh.'**
  String get appointmentCancelNotCancellable;

  /// Shown when the cancel RPC fails outright. States unambiguously that nothing was written, so the patient is never left guessing whether it went through
  ///
  /// In en, this message translates to:
  /// **'Couldn’t cancel this appointment. Nothing was changed — check your connection and try again.'**
  String get appointmentCancelFailed;

  /// Title of the reschedule confirmation sheet
  ///
  /// In en, this message translates to:
  /// **'Move this appointment?'**
  String get appointmentRescheduleConfirmTitle;

  /// The D7-16 reassurance framing. A reschedule must not read as destructive, because the server genuinely holds the original until the replacement is written
  ///
  /// In en, this message translates to:
  /// **'We’ll hold your current time until the new one is confirmed. Nothing is lost — the old appointment stays in your history, linked to the new one.'**
  String get appointmentRescheduleConfirmBody;

  /// Confirm on the reschedule sheet — primary style, never errorRed
  ///
  /// In en, this message translates to:
  /// **'Pick a new time'**
  String get appointmentRescheduleConfirmConfirm;

  /// The explicit safe dismissal on the reschedule sheet
  ///
  /// In en, this message translates to:
  /// **'Keep this time'**
  String get appointmentRescheduleConfirmDismiss;

  /// Debug jump-menu section header for the Phase-7 appointment surfaces
  ///
  /// In en, this message translates to:
  /// **'Appointments (Phase 7) screens'**
  String get debugAppointmentsSection;

  /// Debug jump entry — the patient Appointments tab. The 07-11 seed puts a row in every rail plus a Happening-now row, so it opens populated
  ///
  /// In en, this message translates to:
  /// **'Appointments tab — populated (sign in as the dev patient)'**
  String get debugScreenAppointmentsTab;

  /// Debug jump entry — the patient Appointments tab with all three rails empty (FND-06 requires every entry to be openable in the state it names). Seeding a row and seeding its absence are contradictory, so this state is reached by reassigning the f7… fixtures to the unproxied patient c9…03; the recipe and its inverse are in the comment above `appointmentScreens`
  ///
  /// In en, this message translates to:
  /// **'Appointments tab — EMPTY (run the execute_sql move first)'**
  String get debugScreenAppointmentsTabEmpty;

  /// Debug jump entry — a booked upcoming appointment, the state where the full patient action rail renders
  ///
  /// In en, this message translates to:
  /// **'Appointment detail — upcoming (Reschedule + Cancel live)'**
  String get debugScreenAppointmentDetailUpcoming;

  /// Debug jump entry — the cancelled half of the seeded reschedule pair: slate pill, the Moved-to link row, and the rail reduced to Book again
  ///
  /// In en, this message translates to:
  /// **'Appointment detail — cancelled (Moved to + Book again)'**
  String get debugScreenAppointmentDetailCancelled;

  /// Debug jump entry — the other half of the seeded reschedule pair, carrying the Moved-from link row and the full live rail
  ///
  /// In en, this message translates to:
  /// **'Appointment detail — the replacement (Moved from)'**
  String get debugScreenAppointmentDetailMoved;

  /// Debug jump entry — a timeless waitlist row: no start time, a desired-date sub-line, and the No-time-yet day group
  ///
  /// In en, this message translates to:
  /// **'Appointment detail — waitlisted (no time yet)'**
  String get debugScreenAppointmentDetailWaitlist;

  /// Debug jump entry — step 1 of the booking flow. The seeded catalogue gives ≥2 specialties with a bookable doctor plus 38 with none, so the honest-empty branch is one tap away
  ///
  /// In en, this message translates to:
  /// **'Booking flow — specialty-first discovery'**
  String get debugScreenAppointmentBook;

  /// The bare relative day label used by a compact row (the recovery card's alternatives). Decided on the APPOINTMENT-zone calendar date, never on the device's
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get appointmentDayToday;

  /// The bare relative day label for the following day, same zone rule as appointmentDayToday
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get appointmentDayTomorrow;

  /// App-bar title of the booking flow (steps 1 and 2)
  ///
  /// In en, this message translates to:
  /// **'Book appointment'**
  String get bookAppointmentTitle;

  /// App-bar title when the flow was entered from an appointment's Reschedule action (?rescheduleOf=). Naming the mode in the bar is what stops a patient believing they are creating a second appointment
  ///
  /// In en, this message translates to:
  /// **'Move appointment'**
  String get bookRescheduleTitle;

  /// Step-1 header above the segmented discovery control
  ///
  /// In en, this message translates to:
  /// **'How would you like to find a doctor?'**
  String get bookDiscoveryHeader;

  /// Discovery segment — the DEFAULT (D7-09: a patient's natural mental model, and the path D7-40's aliases exist for)
  ///
  /// In en, this message translates to:
  /// **'By specialty'**
  String get bookModeSpecialty;

  /// Discovery segment — search a doctor by name
  ///
  /// In en, this message translates to:
  /// **'By doctor'**
  String get bookModeProvider;

  /// Discovery segment — browse clinics
  ///
  /// In en, this message translates to:
  /// **'By clinic'**
  String get bookModeFacility;

  /// Visible field label in specialty mode. Labels are always visible above the field, never placeholder-only (the 07-DESIGN-GATE finding on surface 1)
  ///
  /// In en, this message translates to:
  /// **'Search a specialty'**
  String get bookSearchLabelSpecialty;

  /// Hint text in specialty mode — deliberately the words patients actually use, which are the seeded aliases
  ///
  /// In en, this message translates to:
  /// **'e.g. child specialist, ENT, skin'**
  String get bookSearchHintSpecialty;

  /// Visible field label in provider mode
  ///
  /// In en, this message translates to:
  /// **'Search a doctor by name'**
  String get bookSearchLabelProvider;

  /// Hint text in provider mode — states the server's 3-character minimum before the patient hits it, rather than after
  ///
  /// In en, this message translates to:
  /// **'At least 3 letters'**
  String get bookSearchHintProvider;

  /// Visible field label in facility mode
  ///
  /// In en, this message translates to:
  /// **'Search a clinic'**
  String get bookSearchLabelFacility;

  /// Hint text in facility mode — browsing the clinic directory with no query is legitimate
  ///
  /// In en, this message translates to:
  /// **'Leave empty to see them all'**
  String get bookSearchHintFacility;

  /// Sub-line under a specialty row naming the patient-facing alias (D7-40). Shown only when the catalogue records one
  ///
  /// In en, this message translates to:
  /// **'also called {alias}'**
  String bookAliasSubline(String alias);

  /// How many doctors are TAKING APPOINTMENTS in a specialty or at a clinic. It means the doctor publishes hours — never that a free slot exists (…0118's own caution)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No doctors taking appointments} =1{1 doctor taking appointments} other{{count} doctors taking appointments}}'**
  String bookDoctorCount(int count);

  /// Surface 1 one-time inline hint, shown only when the notification permission is BLOCKED (UI-SPEC §16: a refused or blocked permission is never silent). Taps through to reminder preferences
  ///
  /// In en, this message translates to:
  /// **'Reminders are off'**
  String get appointmentsRemindersOffTitle;

  /// Body of the reminders-blocked hint. States the consequence, not the mechanism — the ladder on reminder preferences owns the how
  ///
  /// In en, this message translates to:
  /// **'Turn them on so you get a reminder before each appointment.'**
  String get appointmentsRemindersOffBody;

  /// Surface 3 doctor row: the clinic part of the subtitle when the doctor publishes hours at MORE THAN ONE facility. Which clinic is not guessable (free times, zone and organization_id are all per-facility — the same reason _chooseProvider opens a picker), so the row states the count and the picker resolves it. A single clinic renders its NAME instead, so the =1 case never reaches this string
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} clinics}}'**
  String bookProviderClinicCount(int count);

  /// Sub-line on a doctor row with no published hours. The row STAYS tappable — the time step owns the empty state, and a dead row explains nothing
  ///
  /// In en, this message translates to:
  /// **'No open times'**
  String get bookProviderNoOpenTimes;

  /// Sub-line on a doctor who publishes hours
  ///
  /// In en, this message translates to:
  /// **'Taking appointments'**
  String get bookProviderTakingAppointments;

  /// Step-1 empty when the catalogue itself came back empty with no query typed — distinct from a no-match (M-007: three distinct empties)
  ///
  /// In en, this message translates to:
  /// **'Nothing to show yet'**
  String get bookDiscoveryEmptyTitle;

  /// Body of the no-query empty
  ///
  /// In en, this message translates to:
  /// **'No specialties, doctors or clinics are open for booking right now.'**
  String get bookDiscoveryEmptyBody;

  /// Step-1 no-match in specialty mode, with the next step named rather than implied
  ///
  /// In en, this message translates to:
  /// **'No specialty matches “{query}”. Try a doctor or clinic name instead.'**
  String bookNoMatchSpecialty(String query);

  /// Step-1 no-match in provider mode
  ///
  /// In en, this message translates to:
  /// **'No doctor matches “{query}”. Try a specialty or a clinic instead.'**
  String bookNoMatchProvider(String query);

  /// Step-1 no-match in facility mode
  ///
  /// In en, this message translates to:
  /// **'No clinic matches “{query}”. Try a specialty or a doctor instead.'**
  String bookNoMatchFacility(String query);

  /// The action on the specialty no-match — switches the segment to By doctor and keeps the query
  ///
  /// In en, this message translates to:
  /// **'Search doctors'**
  String get bookSearchDoctorsCta;

  /// The third distinct step-1 empty (M-007): a real, bookable specialty that no doctor publishes hours for
  ///
  /// In en, this message translates to:
  /// **'No doctors are taking appointments in {specialty} yet.'**
  String bookSpecialtyNoDoctors(String specialty);

  /// Body of the specialty-with-no-doctors empty
  ///
  /// In en, this message translates to:
  /// **'Try another specialty.'**
  String get bookSpecialtyNoDoctorsBody;

  /// The facility-mode twin of bookSpecialtyNoDoctors
  ///
  /// In en, this message translates to:
  /// **'No doctors are taking appointments at {facility} yet.'**
  String bookFacilityNoDoctors(String facility);

  /// Step-1 error heading
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load these results'**
  String get bookDiscoveryErrorTitle;

  /// Step-1 error body — states what to do next
  ///
  /// In en, this message translates to:
  /// **'Check your connection and tap Retry.'**
  String get bookDiscoveryErrorBody;

  /// The server's rate_limited refusal (120 calls/hour/caller, …0118), said plainly rather than as a generic failure
  ///
  /// In en, this message translates to:
  /// **'You’ve searched a lot in the last hour. Wait a few minutes and try again.'**
  String get bookSearchRateLimited;

  /// The server's query_too_short refusal — an enumeration guard, explained as a next step
  ///
  /// In en, this message translates to:
  /// **'Type at least 3 letters of the doctor’s name.'**
  String get bookSearchTooShort;

  /// The live D7-08 selector's label when the patient has at least one active dependent
  ///
  /// In en, this message translates to:
  /// **'Booking for: {name}'**
  String bookingForLabel(String name);

  /// The self option in the Booking-for selector
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get bookingForYou;

  /// The STATIC, non-tappable label shown when the patient has no active relationships — never a dead dropdown (the DF-76 honesty rule)
  ///
  /// In en, this message translates to:
  /// **'Booking for you'**
  String get bookingForStatic;

  /// A dependent option, e.g. Ayesha (child)
  ///
  /// In en, this message translates to:
  /// **'{name} ({relationship})'**
  String bookingForOption(String name, String relationship);

  /// Fallback when a dependent's patient record carries no name at all. It describes what is known rather than inventing a name (ENGINEERING.md §2.1)
  ///
  /// In en, this message translates to:
  /// **'Family member ({relationship})'**
  String bookingForUnnamedDependent(String relationship);

  /// Title of the Booking-for picker sheet
  ///
  /// In en, this message translates to:
  /// **'Who is this appointment for?'**
  String get bookingForSheetTitle;

  /// Shown under the selector when the subject read failed. The control still says Booking for: You, because that option is always true
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load your family members. Tap to retry.'**
  String get bookingForError;

  /// Honest state when api_list_booking_subjects returns no self row — a staff account on the patient booking route. Never a silent empty selector
  ///
  /// In en, this message translates to:
  /// **'We couldn’t find your patient record, so booking for yourself isn’t available on this account.'**
  String get bookingForMissingSelf;

  /// Step-2 section header above the date strip
  ///
  /// In en, this message translates to:
  /// **'Pick a time'**
  String get bookPickTimeTitle;

  /// Screen-reader label for a selectable date square
  ///
  /// In en, this message translates to:
  /// **'{date}, times available'**
  String bookDateAvailableSemantic(String date);

  /// Screen-reader label for a dimmed, non-selectable date square — never a silently-dead tap (UI-SPEC surface 4)
  ///
  /// In en, this message translates to:
  /// **'{date}, no times'**
  String bookDateNoneSemantic(String date);

  /// Appended for today's square, so the dot marker is not the only carrier of that fact
  ///
  /// In en, this message translates to:
  /// **'{date}, today'**
  String bookDateTodaySemantic(String date);

  /// Part-of-day group header for free times before noon
  ///
  /// In en, this message translates to:
  /// **'Morning'**
  String get bookPartMorning;

  /// Part-of-day group header for free times from noon to 5 pm
  ///
  /// In en, this message translates to:
  /// **'Afternoon'**
  String get bookPartAfternoon;

  /// Part-of-day group header for free times from 5 pm
  ///
  /// In en, this message translates to:
  /// **'Evening'**
  String get bookPartEvening;

  /// The quiet honesty line under the free-times list. The list is advisory and the EXCLUDE constraint is the authority — said once, calmly, rather than surprising the patient at the recovery card
  ///
  /// In en, this message translates to:
  /// **'Times can be taken by someone else while you’re choosing.'**
  String get bookTimesHonesty;

  /// Step-2 empty when the day carries no published hours at all (a closed override, a weekend, or no template covers it)
  ///
  /// In en, this message translates to:
  /// **'{date} — the clinic is closed.'**
  String bookDayClosed(String date);

  /// Body of the day-closed empty
  ///
  /// In en, this message translates to:
  /// **'Pick another day from the strip above.'**
  String get bookDayClosedBody;

  /// DF-113: the closure notice shown BESIDE the date strip, because a closed day is dimmed and non-selectable and so can never be opened. Names the soonest closed day in the strip and the staff-recorded reason, shown verbatim
  ///
  /// In en, this message translates to:
  /// **'Closed {date} — {reason}'**
  String bookStripClosedNotice(String date, String reason);

  /// Body of the day-closed empty when the override carries a recorded reason (DF-113). The reason is staff-authored free text and is shown verbatim; it leads, because it is the part the patient does not already know from the title
  ///
  /// In en, this message translates to:
  /// **'{reason} — pick another day from the strip above.'**
  String bookDayClosedReason(String reason);

  /// Step-2 empty when hours ARE published but every window is taken — a different state from closed, with a different next step (M-007)
  ///
  /// In en, this message translates to:
  /// **'No free times on {date}.'**
  String bookDayFull(String date);

  /// The one-tap jump offered under the day-full empty. Carries the DAY as well as the time, because the next opening is often not on the day being viewed
  ///
  /// In en, this message translates to:
  /// **'The next opening is {when}'**
  String bookDayFullNext(String when);

  /// The third distinct step-2 empty (M-007): nothing free anywhere in the horizon
  ///
  /// In en, this message translates to:
  /// **'This doctor has no open times in the next 14 days.'**
  String get bookHorizonEmpty;

  /// Body of the horizon-empty state. It deliberately does NOT offer a waitlist: the waitlist status is schema-reserved with no producer this phase (DF-99/DF-100), so the button would do nothing
  ///
  /// In en, this message translates to:
  /// **'Try another doctor or clinic, or check back later.'**
  String get bookHorizonEmptyBody;

  /// Step-2 error heading
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load available times'**
  String get bookTimesErrorTitle;

  /// Step-2 error body
  ///
  /// In en, this message translates to:
  /// **'Check your connection and tap Retry.'**
  String get bookTimesErrorBody;

  /// Title of the confirm sheet (step 3)
  ///
  /// In en, this message translates to:
  /// **'Book this appointment?'**
  String get bookConfirmTitle;

  /// The subject line on the confirm sheet, so booking for a dependent is never ambiguous
  ///
  /// In en, this message translates to:
  /// **'For: {name}'**
  String bookConfirmFor(String name);

  /// The primary action on the confirm sheet
  ///
  /// In en, this message translates to:
  /// **'Confirm booking'**
  String get bookConfirmCta;

  /// The primary action when a self-overlap was found. Normal `primary` style, NEVER errorRed — nothing destructive is happening and the real-world case (bringing a relative) is legitimate
  ///
  /// In en, this message translates to:
  /// **'Book anyway'**
  String get bookConfirmAnyway;

  /// The explicit safe dismissal on the confirm sheet — never a bare Cancel
  ///
  /// In en, this message translates to:
  /// **'Pick another time'**
  String get bookConfirmDismiss;

  /// The confirm action in reschedule mode — the server cancels the original and writes the linked replacement in ONE subtransaction
  ///
  /// In en, this message translates to:
  /// **'Move to this time'**
  String get bookRescheduleCta;

  /// Confirmation after a successful booking
  ///
  /// In en, this message translates to:
  /// **'Appointment booked — {date} at {time}. We’ll remind you 24 hours and 3 hours before.'**
  String bookSuccess(String date, String time);

  /// Shown when the booking RPC fails outright. States unambiguously that nothing was written, so the patient is never left guessing
  ///
  /// In en, this message translates to:
  /// **'Couldn’t book that time right now. Nothing was booked — check your connection and try again.'**
  String get bookFailed;

  /// The typed not_bookable/day_closed refusal — the published hours changed between the list being read and the tap
  ///
  /// In en, this message translates to:
  /// **'The clinic isn’t open then any more. Pick another time.'**
  String get bookRefusedDayClosed;

  /// The typed not_bookable refusal for off_template / bad_duration
  ///
  /// In en, this message translates to:
  /// **'That time is no longer on the doctor’s published hours. Pick another time.'**
  String get bookRefusedOffTemplate;

  /// The typed not_bookable/in_the_past refusal (DF-112) — the window started before the tap landed. Distinct from off_template because the time was valid, it has simply gone, so the next step is a LATER time rather than a different one
  ///
  /// In en, this message translates to:
  /// **'That time has already passed. Pick a later one.'**
  String get bookRefusedInThePast;

  /// The typed not_authorized refusal — the proxy relationship the selector offered is no longer active server-side. The server re-checks; the selector was only ever convenience (T-07-38)
  ///
  /// In en, this message translates to:
  /// **'You can’t book for this person. Pick someone else under “Booking for”.'**
  String get bookRefusedNotAuthorized;

  /// The StatusPill on the self-overlap card — labAbnormal, icon + label, never colour alone
  ///
  /// In en, this message translates to:
  /// **'Overlaps'**
  String get bookOverlapPill;

  /// Heading of the D7-04 self-overlap warning. Advisory — this must NOT read as an error
  ///
  /// In en, this message translates to:
  /// **'You already have an appointment at this time'**
  String get bookOverlapTitle;

  /// Body of the self-overlap warning, naming the clashing appointment's own time
  ///
  /// In en, this message translates to:
  /// **'{when} is already booked for you. That’s fine if you’re bringing someone else — otherwise pick another time.'**
  String bookOverlapBody(String when);

  /// The partial state: more than one clashing appointment
  ///
  /// In en, this message translates to:
  /// **'You already have {count} appointments at this time. That’s fine if you’re bringing someone else — otherwise pick another time.'**
  String bookOverlapBodyMultiple(int count);

  /// The FAIL-OPEN state: the overlap read failed, so the warning cannot be shown and Confirm stays ENABLED. An overlap is a courtesy warning, not a safety gate — the deliberate inverse of the Phase-6 fail-CLOSED dispense gate
  ///
  /// In en, this message translates to:
  /// **'We couldn’t check your other appointments.'**
  String get bookOverlapCheckFailed;

  /// Heading of the D7-13 race-loser recovery card — a first-class state, never a snackbar and never a dead end
  ///
  /// In en, this message translates to:
  /// **'That time was just taken'**
  String get bookSlotTakenTitle;

  /// Body of the recovery card when alternatives are available
  ///
  /// In en, this message translates to:
  /// **'Someone booked {time} a moment before you. Here are the next free times:'**
  String bookSlotTakenBody(String time);

  /// The recovery card's day-full variant — the alternatives that came back are on another day, so the rows carry their own day
  ///
  /// In en, this message translates to:
  /// **'Someone booked {time} a moment before you, and {date} is now full.'**
  String bookSlotTakenDayFull(String time, String date);

  /// The recovery card's empty variant — next_free came back empty. Honest about having nothing to offer instead of showing an empty list
  ///
  /// In en, this message translates to:
  /// **'Someone booked {time} a moment before you, and there are no other open times we can offer right now.'**
  String bookSlotTakenNothingLeft(String time);

  /// One alternative ROW on the recovery card. It carries the DAY as well as the range because next_free can roll onto another day, and a bare time is a date misread (the founder's own reason for choosing rows over chips)
  ///
  /// In en, this message translates to:
  /// **'{day} · {range}'**
  String bookSlotTakenAlternative(String day, String range);

  /// Returns from the recovery card to the date strip
  ///
  /// In en, this message translates to:
  /// **'See all times'**
  String get bookSlotTakenSeeAll;

  /// MANDATORY on the recovery card during a RESCHEDULE. The server holds the cancel and the insert in one subtransaction, so a lost race unwinds both and the original genuinely survives — this line states the fact (07-RESEARCH Pitfall 9)
  ///
  /// In en, this message translates to:
  /// **'Your original appointment is still booked.'**
  String get bookSlotTakenOriginalSafe;

  /// Confirmation after a successful reschedule
  ///
  /// In en, this message translates to:
  /// **'Moved to {when}. Your old appointment is cancelled and linked in your history.'**
  String bookRescheduleSuccess(String when);

  /// The typed not_reschedulable refusal — a RESULT, not an error, and never a silent no-op
  ///
  /// In en, this message translates to:
  /// **'This appointment can no longer be moved — it has already moved on. Go back and refresh.'**
  String get bookRescheduleNotReschedulable;

  /// Shown when the reschedule RPC fails outright
  ///
  /// In en, this message translates to:
  /// **'Couldn’t move this appointment. Nothing was changed — check your connection and try again.'**
  String get bookRescheduleFailed;

  /// The step-2 provider header, e.g. Dr Ayesha Khan · Pediatrics. Composed from parts that the discovery search actually returned — never a fabricated title
  ///
  /// In en, this message translates to:
  /// **'{name} · {detail}'**
  String bookProviderHeaderLine(String name, String detail);

  /// Shown when the chosen doctor publishes hours at more than one facility — the appointment's zone and free times are per-facility, so this cannot be guessed
  ///
  /// In en, this message translates to:
  /// **'Which clinic?'**
  String get bookPickClinicTitle;

  /// Rendered when the label read returned no practitioner name for a row. States the gap instead of leaving a bare separator or inventing a name
  ///
  /// In en, this message translates to:
  /// **'Doctor not named'**
  String get appointmentUnknownProvider;

  /// Debug jump entry — step 2. The 07-07 seed publishes Mon-Fri 09:00-13:00 / 17:00-20:00, so the chip grid is populated; search the dev doctor by name to reach it
  ///
  /// In en, this message translates to:
  /// **'Booking flow — free times (dev doctor, next weekday)'**
  String get debugScreenAppointmentBookTimes;

  /// Debug jump entry — surface 6. The seeded f7…08 overbook row means the dev patient already has a live appointment at 12:00 while the slot still renders FREE, so the warning is one tap away
  ///
  /// In en, this message translates to:
  /// **'Booking flow — SELF-OVERLAP (tap 12:00 next weekday)'**
  String get debugScreenAppointmentBookOverlap;

  /// Debug jump entry — surface 7. A race cannot be seeded, so the entry is paired with an execute_sql one-liner in the menu's own comment, exactly as the labs and pharmacy spike entries are
  ///
  /// In en, this message translates to:
  /// **'Booking flow — SLOT-TAKEN recovery (needs a competing insert)'**
  String get debugScreenAppointmentBookRecovery;

  /// Debug jump entry — surface 5. The seed gives the dev patient one ACTIVE and one INACTIVE relationship, so the selector is live and the inactive one is provably absent
  ///
  /// In en, this message translates to:
  /// **'Booking flow — BOOKING FOR a dependent'**
  String get debugScreenAppointmentBookDependent;

  /// Debug jump entry — the day-closed empty. The 07-07 seed puts a `closed` override on the next weekday after (today + 7); pick it in the date strip
  ///
  /// In en, this message translates to:
  /// **'Booking flow — day CLOSED by an override'**
  String get debugScreenAppointmentBookClosed;

  /// The doctor + nurse shells' new Schedule tab (Plan 07-13, D7-30) — inserted at index 1 in both
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get navSchedule;

  /// Provider schedule screen title (UI-SPEC surface 10)
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get scheduleTitle;

  /// The Day segment of the Day/Week toggle. Day is the DEFAULT (QUAL-02 / D7-31)
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get scheduleViewDay;

  /// The Week segment — a 7-row list of day summaries, deliberately NOT a rendered time grid (D7-31 chose the day list for low-end Android)
  ///
  /// In en, this message translates to:
  /// **'Week'**
  String get scheduleViewWeek;

  /// Returns the day pager to today, which also returns the view to the LIVE provider
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get scheduleToday;

  /// Tooltip / screen-reader label for the pager's back arrow
  ///
  /// In en, this message translates to:
  /// **'Previous day'**
  String get schedulePreviousDay;

  /// Tooltip / screen-reader label for the pager's forward arrow
  ///
  /// In en, this message translates to:
  /// **'Next day'**
  String get scheduleNextDay;

  /// Shown only to a staff member with no practitioner row of their own (a nurse / receptionist), who is viewing a doctor's schedule by choice rather than their own
  ///
  /// In en, this message translates to:
  /// **'Change doctor'**
  String get scheduleChangeDoctor;

  /// Stat tile — appointments with status `booked` on the selected day
  ///
  /// In en, this message translates to:
  /// **'Booked'**
  String get scheduleStatBooked;

  /// Stat tile — patients who are here and waiting
  ///
  /// In en, this message translates to:
  /// **'Arrived'**
  String get scheduleStatArrived;

  /// Stat tile — bookable WINDOWS still open on the selected day. An em dash instead of a number means the free-times read failed; a confident 0 would be a claim we cannot make
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get scheduleStatFree;

  /// The pinned strip listing patients who have arrived. Rendered as a plain surface card + labAbnormal border + StatusPill — NOT the 0.14-wash _NeedsAttention form, which D6-45 measured at 4.19 (sub-AA) behind a status pill
  ///
  /// In en, this message translates to:
  /// **'Arrived, waiting'**
  String get scheduleArrivedWaiting;

  /// One collapsed run of contiguous free windows, e.g. '9:20 – 10:00 AM free'. Dimmed with the textSecondary token, never opacity
  ///
  /// In en, this message translates to:
  /// **'{range} free'**
  String scheduleFreeWindow(String range);

  /// The free/busy grid is ADVISORY (LBF-6): the EXCLUDE constraint is the authority and the list can be milliseconds stale. Said once, quietly, rather than surprising the provider later
  ///
  /// In en, this message translates to:
  /// **'Free times can be taken by a patient while you\'re looking.'**
  String get scheduleAdvisoryNote;

  /// Empty 1 of 4 — hours ARE published, nobody has booked them
  ///
  /// In en, this message translates to:
  /// **'No appointments on {day}'**
  String scheduleEmptyNoAppointmentsTitle(String day);

  /// Body of the hours-published empty
  ///
  /// In en, this message translates to:
  /// **'Booked times show here as patients take them.'**
  String get scheduleEmptyNoAppointmentsBody;

  /// Empty 2 of 4 — the day resolves to no bookable windows and NO override closed it: a weekend, or a weekday the weekly template never opened. The `closed` override case is now split out into scheduleEmptyClosedTitle. This description previously said guessing WHY would be a fabrication (DF-113) — that was true while api_get_available_slots was the only source, because a closed day and a weekend both return an empty grid. It is no longer the situation: api_get_availability_editor (…0124) discloses the override itself, so the closed case is now READ rather than inferred, and only the genuinely unknown remainder lands here
  ///
  /// In en, this message translates to:
  /// **'No hours are published for {day}'**
  String scheduleEmptyNoHoursTitle(String day);

  /// Body of the no-hours empty
  ///
  /// In en, this message translates to:
  /// **'Patients can\'t book this day until weekly hours cover it.'**
  String get scheduleEmptyNoHoursBody;

  /// Empty 3 of 4 — an availability OVERRIDE closed this specific date (D7-01b). Distinct from empty 2 because the day is already CORRECT and needs stating, not fixing: empty 2 invites publishing hours, this one does not
  ///
  /// In en, this message translates to:
  /// **'{day} — closed'**
  String scheduleEmptyClosedTitle(String day);

  /// Body of the closed-day empty when the override carries NO reason. Never guesses a reason
  ///
  /// In en, this message translates to:
  /// **'You closed this date. Patients can\'t book it.'**
  String get scheduleEmptyClosedBody;

  /// Body of the closed-day empty when the practitioner recorded a reason on the override ('Eid holiday'). The reason is READ from the override row, never invented
  ///
  /// In en, this message translates to:
  /// **'{reason} · Patients can\'t book this date.'**
  String scheduleEmptyClosedBodyWithReason(String reason);

  /// Empty 4 of 4 — the day publishes no windows YET carries appointments, which is the real D7-01b outcome of closing a day that already had bookings: closing stops NEW bookings, it does not cancel existing ones. Used when the day is NOT known to be closed by an override; see scheduleRowsOnClosedDayNotice for when it is
  ///
  /// In en, this message translates to:
  /// **'These appointments sit outside the hours published for this day. They are not cancelled.'**
  String get scheduleRowsOutsideHoursNotice;

  /// The sharper form of scheduleRowsOutsideHoursNotice for a day KNOWN to be closed by an override. Same D7-01b fact — closing never cancels what is already booked — stated with the cause named instead of the generic 'outside published hours', which also covers an unpublished weekday
  ///
  /// In en, this message translates to:
  /// **'You closed this date, so no one can book it. These appointments were booked before that and still stand.'**
  String get scheduleRowsOnClosedDayNotice;

  /// The free/busy read failed while the schedule read succeeded. States exactly which half is missing rather than blanking a day the provider can still work from
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the free times for this day. The appointments below are up to date.'**
  String get scheduleFreeWindowsUnavailable;

  /// Schedule load failure (UI-SPEC surface 10 error state)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the schedule'**
  String get scheduleErrorTitle;

  /// Body of the schedule error state
  ///
  /// In en, this message translates to:
  /// **'Check your connection and tap Retry. Nothing has changed.'**
  String get scheduleErrorBody;

  /// The QUIET realtime-drop affordance on the today view — never a red error for a socket blip; the last-good day stays on screen
  ///
  /// In en, this message translates to:
  /// **'Reconnecting…'**
  String get scheduleReconnecting;

  /// The buffered-arrivals pill. Changes arriving while the list is SCROLLED are buffered rather than applied live, so a row never moves under a finger about to tap 'Mark arrived'
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 schedule change} other{{count} schedule changes}}'**
  String scheduleChanges(int count);

  /// Shown when the last successful reconcile is older than 2x the 60s heartbeat. A fake-live view is worse than a stale one that admits it
  ///
  /// In en, this message translates to:
  /// **'Last updated {time}'**
  String scheduleLastUpdated(String time);

  /// One week-toggle row's counts. The same three definitions the day view's stat tiles use — one rule, not two
  ///
  /// In en, this message translates to:
  /// **'{booked} booked · {arrived} arrived · {free} free'**
  String scheduleWeekRowSummary(int booked, int arrived, int free);

  /// A week row for a day with no bookable windows AND no closing override — stated instead of showing '0 free', which would imply hours exist and are full. A day closed on purpose gets scheduleWeekRowClosed instead
  ///
  /// In en, this message translates to:
  /// **'No hours published'**
  String get scheduleWeekRowNoHours;

  /// A week row for a date an availability override CLOSED. The week must make the same distinction the day view does, or the defect is merely moved one surface over
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get scheduleWeekRowClosed;

  /// Shown to a staff member with no practitioner row of their own. D7-07 admits any active facility member to the facility's schedules, so the subject is a genuine choice rather than a missing value
  ///
  /// In en, this message translates to:
  /// **'Whose schedule?'**
  String get schedulePickPractitionerTitle;

  /// Body of the practitioner picker
  ///
  /// In en, this message translates to:
  /// **'Pick a doctor at this clinic to see their day.'**
  String get schedulePickPractitionerBody;

  /// The acting user holds no facility membership, so there is no schedule to scope to. Not an error — a state a picker cannot fix
  ///
  /// In en, this message translates to:
  /// **'No clinic is linked to your account'**
  String get scheduleNoFacilityTitle;

  /// Body of the no-facility state
  ///
  /// In en, this message translates to:
  /// **'Ask an admin to add you to a facility. This tab shows its schedule once they do.'**
  String get scheduleNoFacilityBody;

  /// The facility has no practitioner with an active availability template, so there is no day to open
  ///
  /// In en, this message translates to:
  /// **'No doctors publish hours here yet'**
  String get scheduleNoPractitionersTitle;

  /// Body of the no-practitioners state
  ///
  /// In en, this message translates to:
  /// **'A doctor\'s day appears here once they publish their weekly hours.'**
  String get scheduleNoPractitionersBody;

  /// Lifecycle action on a `booked` row (D7-20). No confirm — cheap and low-stakes. ONE shared widget renders this in all three places (detail rail, schedule row, worklist row)
  ///
  /// In en, this message translates to:
  /// **'Mark arrived'**
  String get appointmentActionMarkArrived;

  /// Lifecycle action on an `arrived` row. Routes through the same api_arrive_appointment call, which opens OR RESUMES the encounter through the ...0069 bootstrap rather than duplicating it (DF-57)
  ///
  /// In en, this message translates to:
  /// **'Start encounter'**
  String get appointmentActionStartEncounter;

  /// Lifecycle action — staff, manual, confirmed (D7-19). There is no automated sweep, so no copy may imply one
  ///
  /// In en, this message translates to:
  /// **'Mark no-show'**
  String get appointmentActionMarkNoShow;

  /// Confirmation after marking arrived, using the name the ...0069 bootstrap disclosed
  ///
  /// In en, this message translates to:
  /// **'{name} marked arrived.'**
  String appointmentArriveSuccess(String name);

  /// The same confirmation when the record carried no name. The generic form is a TRUE statement; inventing a name would not be (ENGINEERING.md 2.1)
  ///
  /// In en, this message translates to:
  /// **'Marked arrived.'**
  String get appointmentArriveSuccessGeneric;

  /// The typed not_arrivable refusal — a RESULT, not an error, and never a silent no-op (T-07-35)
  ///
  /// In en, this message translates to:
  /// **'This appointment has already moved on — nothing changed. Pull down to refresh.'**
  String get appointmentArriveNotArrivable;

  /// The DF-57 resume path. `resumed` is MEASURED server-side before the bootstrap runs, so this says what happened rather than guessing
  ///
  /// In en, this message translates to:
  /// **'Resuming {name}\'s open visit.'**
  String appointmentEncounterResuming(String name);

  /// The resume line when no name was disclosed
  ///
  /// In en, this message translates to:
  /// **'Resuming the open visit.'**
  String get appointmentEncounterResumingGeneric;

  /// A fresh encounter was opened (nothing was resumed)
  ///
  /// In en, this message translates to:
  /// **'Encounter started for {name}.'**
  String appointmentEncounterStarted(String name);

  /// The fresh-encounter line when no name was disclosed
  ///
  /// In en, this message translates to:
  /// **'Encounter started.'**
  String get appointmentEncounterStartedGeneric;

  /// Lifecycle write failure. Never ambiguous about whether it went through: every refusal is evaluated before any write server-side
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update this appointment. Nothing changed — check your connection and try again.'**
  String get appointmentLifecycleFailed;

  /// The D7-19 destructive confirmation title
  ///
  /// In en, this message translates to:
  /// **'Mark as no-show?'**
  String get appointmentNoShowConfirmTitle;

  /// The confirmation body. The UI-SPEC's wording names the patient; no shipped provider read path discloses a patient NAME for an appointment (DF-114), so the sentence is built around the time instead of fabricating one
  ///
  /// In en, this message translates to:
  /// **'{when} will be recorded as not attended. It goes on the patient\'s appointment history — ask an admin if it needs correcting.'**
  String appointmentNoShowConfirmBody(String when);

  /// UI-SPEC open item 6, reconciled at execute time against the SHIPPED predicate: `noshow` is outside ...0114's partial EXCLUDE (booked/arrived/fulfilled) AND outside ...0115's identical `taken` anti-join, and authz.is_bookable_window has no past-time gate — so the window really is bookable again. And there is no sweep (D7-19), so nothing is offered to anyone automatically
  ///
  /// In en, this message translates to:
  /// **'The time stops being held — if it hasn\'t passed, other patients can book it again. Nobody is offered it automatically.'**
  String get appointmentNoShowFreedWindowNote;

  /// The destructive confirm (errorRed)
  ///
  /// In en, this message translates to:
  /// **'Mark no-show'**
  String get appointmentNoShowConfirmConfirm;

  /// The EXPLICIT safe dismissal — never 'Cancel'/'OK'
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get appointmentNoShowConfirmDismiss;

  /// Confirmation after a successful no-show
  ///
  /// In en, this message translates to:
  /// **'Recorded as a no-show.'**
  String get appointmentNoShowSuccess;

  /// The typed not_noshowable refusal — a RESULT, stated rather than swallowed
  ///
  /// In en, this message translates to:
  /// **'This appointment has already moved on — nothing changed. Pull down to refresh.'**
  String get appointmentNoShowNotNoshowable;

  /// The additive worklist Home section (D7-30, UI-SPEC surface 11) — after 'Needs attention', before 'Today's patients': the schedule is the day's plan, the worklist is the day's work
  ///
  /// In en, this message translates to:
  /// **'Today\'s appointments'**
  String get worklistSectionTodayAppointments;

  /// The section's inline empty, using the same _InlineEmpty treatment as its neighbours
  ///
  /// In en, this message translates to:
  /// **'No appointments today.'**
  String get worklistTodayAppointmentsEmpty;

  /// The section header's trailing action → the Schedule tab
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get worklistSeeAllSchedule;

  /// The section's own quiet loading line. It never raises the worklist's error/skeleton chrome (UI-SPEC surface 11) — but a silent gap would leave the reader unable to tell 'still loading' from 'nothing booked'
  ///
  /// In en, this message translates to:
  /// **'Loading today\'s appointments…'**
  String get worklistTodayAppointmentsLoading;

  /// Debug jump entry 13. The 07-11 seed puts f7…02 `arrived` at the CURRENT half-hour on the dev doctor, so the Arrived-waiting strip and its inline Start-encounter are on screen immediately, alongside collapsed free windows from the 07-07 template
  ///
  /// In en, this message translates to:
  /// **'Provider schedule — TODAY (live, arrived strip)'**
  String get debugScreenScheduleToday;

  /// Debug jump entry 15. Tap Week: seven rows with per-day booked/arrived/free counts. The weekend rows show 'No hours published' (the 07-07 template is Mon-Fri), which is the honest distinction from a published-but-empty day
  ///
  /// In en, this message translates to:
  /// **'Provider schedule — WEEK toggle (7 day summaries)'**
  String get debugScreenScheduleWeek;

  /// Debug jump entry 14. Page forward to the `custom` override day the 07-07 seed places (10:00-12:00, 20-minute slots, the weekday after the `closed` one, roughly 8 days out): its slots carry source='override', so the day header shows the Hours-changed chip. Page back one weekday to the `closed` override (seed.sql ac000000-…-0001): it renders the CLOSED empty ('{day} — closed' plus the recorded reason), which is a DIFFERENT state from the no-hours empty. Previously the two were indistinguishable because api_get_available_slots returns an empty grid for both (DF-113); the schedule now reads api_get_availability_editor (…0124) for the override itself
  ///
  /// In en, this message translates to:
  /// **'Provider schedule — OVERRIDE day (Hours changed chip)'**
  String get debugScreenScheduleOverrideDay;

  /// Debug jump entry 16. The dev nurse has no practitioners row, so the tab opens on the 'Whose schedule?' picker listing the facility's doctors — the D7-07 receptionist seam. Signing in as the nurse first is what makes this state real
  ///
  /// In en, this message translates to:
  /// **'Provider schedule — NURSE (pick whose schedule)'**
  String get debugScreenScheduleNurse;

  /// Debug jump entry 11. Opens the seeded `arrived` appointment f7…02 with the STAFF rail, so Start encounter + Mark no-show render. As a patient account this route is redirected away — sign in as the doctor or nurse
  ///
  /// In en, this message translates to:
  /// **'Appointment detail — CLINICIAN rail (arrived)'**
  String get debugScreenClinicianAppointmentArrived;

  /// D7-24 / UI-SPEC 16b — the ONE device-notification title, for every lead. Deliberately generic: it is the string a locked screen shows, so it names no provider, specialty, facility or patient
  ///
  /// In en, this message translates to:
  /// **'Appointment reminder'**
  String get reminderNotificationTitle;

  /// UI-SPEC 16b, the 24-hour-lead body. {time} already carries the zone suffix when the phone is on a different clock, which is what produces the spec's cross-zone row
  ///
  /// In en, this message translates to:
  /// **'You have an appointment tomorrow at {time}.'**
  String reminderNotificationBodyTomorrow(String time);

  /// UI-SPEC 16b, the 3-hour-lead body — the reminder and the appointment fall on the same calendar date in the APPOINTMENT's zone
  ///
  /// In en, this message translates to:
  /// **'You have an appointment at {time} today.'**
  String reminderNotificationBodyToday(String time);

  /// The 2-day and 1-week leads, which UI-SPEC 16b does not tabulate. 'Tomorrow' would be false and a bare time would be a date misread, so the day is named — the same additive rule the Time & Timezone Display Contract §4 states for relative forms
  ///
  /// In en, this message translates to:
  /// **'You have an appointment on {day} at {time}.'**
  String reminderNotificationBodyOnDay(String day, String time);

  /// UI-SPEC 16b, the ≤1-hour-lead body. At this range the relative form is what the patient needs, and dropping the clock reading sidesteps the cross-zone question rather than answering it
  ///
  /// In en, this message translates to:
  /// **'{hours, plural, =1{You have an appointment in 1 hour.} other{You have an appointment in {hours} hours.}}'**
  String reminderNotificationBodyInHours(int hours);

  /// A sub-hour custom lead. The server accepts leads down to 5 minutes (authz.reminder_leads_valid), so a lead the chip set does not offer can still exist on the account
  ///
  /// In en, this message translates to:
  /// **'{minutes, plural, =1{You have an appointment in 1 minute.} other{You have an appointment in {minutes} minutes.}}'**
  String reminderNotificationBodyInMinutes(int minutes);

  /// UI-SPEC 16b — the Android notification-channel name. USER-VISIBLE in the system notification settings, so it is copy and belongs here, not in the service
  ///
  /// In en, this message translates to:
  /// **'Appointment reminders'**
  String get reminderChannelName;

  /// UI-SPEC 16b — the Android notification-channel description, also user-visible in system settings
  ///
  /// In en, this message translates to:
  /// **'Reminders for your upcoming appointments'**
  String get reminderChannelDescription;

  /// UI-SPEC surface 9 title
  ///
  /// In en, this message translates to:
  /// **'Appointment reminders'**
  String get reminderPrefsTitle;

  /// The Settings-hub row subtitle for surface 9, matching the Appearance / Record-sharing rows' register
  ///
  /// In en, this message translates to:
  /// **'When to be reminded before an appointment'**
  String get settingsRemindersSubtitle;

  /// Surface 9 body copy, above the lead-time chips
  ///
  /// In en, this message translates to:
  /// **'Choose when you\'d like to be reminded before an appointment.'**
  String get reminderPrefsIntro;

  /// The chip-set heading. Reads as the start of each chip's sentence — 'Remind me · 24 hours before'
  ///
  /// In en, this message translates to:
  /// **'Remind me'**
  String get reminderPrefsLeadsHeading;

  /// Lead chip, 10080 minutes
  ///
  /// In en, this message translates to:
  /// **'1 week before'**
  String get reminderPrefsLeadWeek;

  /// Lead chip, 2880 minutes
  ///
  /// In en, this message translates to:
  /// **'2 days before'**
  String get reminderPrefsLeadTwoDays;

  /// Lead chip, 1440 minutes — ON by default (D7-23)
  ///
  /// In en, this message translates to:
  /// **'24 hours before'**
  String get reminderPrefsLeadDay;

  /// Lead chip, 180 minutes — ON by default (D7-23)
  ///
  /// In en, this message translates to:
  /// **'3 hours before'**
  String get reminderPrefsLeadThreeHours;

  /// Lead chip, 60 minutes
  ///
  /// In en, this message translates to:
  /// **'1 hour before'**
  String get reminderPrefsLeadHour;

  /// A lead held on the account that the chip set does not offer. The server accepts 5 minutes to 14 days, so an account can legitimately carry one — showing it (selected) is the honest answer; silently dropping it would delete a setting the patient made
  ///
  /// In en, this message translates to:
  /// **'{minutes} minutes before'**
  String reminderPrefsLeadCustom(int minutes);

  /// UI-SPEC surface 9 EMPTY state. All leads off is ALLOWED, and the copy says what the patient still gets rather than treating the choice as a problem
  ///
  /// In en, this message translates to:
  /// **'Reminders off — you\'ll still see appointments in the app.'**
  String get reminderPrefsAllOff;

  /// D7-39's accepted residual gap, stated where the patient can see it. Closing it needs true push (DF-97, Phase 10)
  ///
  /// In en, this message translates to:
  /// **'Reminders are scheduled on this phone. If you sign in on another device, set them there too.'**
  String get reminderPrefsOnThisPhoneNote;

  /// Surface 9 PARTIAL state — the local selection is applied while the server write is in flight
  ///
  /// In en, this message translates to:
  /// **'Saved. Syncing…'**
  String get reminderPrefsSaving;

  /// Surface 9 IDEAL state confirmation
  ///
  /// In en, this message translates to:
  /// **'Reminder settings saved.'**
  String get reminderPrefsSaved;

  /// Surface 9 ERROR state — what failed and what to do (UX-PATTERNS P2)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your reminder settings. Tap Retry.'**
  String get reminderPrefsSaveFailed;

  /// The cold-read failure. Distinct from the SAVE failure because the two need different next steps
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your reminder settings.'**
  String get reminderPrefsLoadFailed;

  /// The retry affordance on both failure states
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get reminderPrefsRetry;

  /// The typed invalid_lead_minutes refusal from api_set_reminder_preferences — a RESULT, not an exception, and it says plainly that no write happened
  ///
  /// In en, this message translates to:
  /// **'Those reminder times weren\'t accepted. Nothing was changed.'**
  String get reminderPrefsInvalidLeads;

  /// Permission-ladder card, rung 1 — Android 13+ has not been asked yet
  ///
  /// In en, this message translates to:
  /// **'Turn on notifications'**
  String get reminderPermissionNotRequestedTitle;

  /// Rung 1 body
  ///
  /// In en, this message translates to:
  /// **'Reminders need permission to show notifications on this phone.'**
  String get reminderPermissionNotRequestedBody;

  /// Rung 1 action — runs the system prompt
  ///
  /// In en, this message translates to:
  /// **'Allow notifications'**
  String get reminderPermissionNotRequestedAction;

  /// Permission-ladder card, rung 2 — refused, so the app can no longer prompt
  ///
  /// In en, this message translates to:
  /// **'Notifications are blocked'**
  String get reminderPermissionBlockedTitle;

  /// Rung 2 body. States the consequence exactly, names the EXACT path, and says nothing about the appointments themselves is affected. The path is spelled out because there is no button: once Android's prompt is spent, requestNotificationsPermission() returns a refusal WITHOUT showing anything, so an 'Open settings' button would be a dead tap. Opening the system settings screen directly needs a dependency this plan is not authorised to add — registered as DF-117
  ///
  /// In en, this message translates to:
  /// **'No reminder can reach you until you turn notifications back on: Settings › Apps › Wumi Health › Notifications. Your appointments are still in the app.'**
  String get reminderPermissionBlockedBody;

  /// Permission-ladder card, rung 3 — the Android 14 default. NOT an error: the reminder still fires
  ///
  /// In en, this message translates to:
  /// **'Reminders may arrive a few minutes late'**
  String get reminderPermissionExactRefusedTitle;

  /// UI-SPEC surface 16 PARTIAL copy. The degrade is stated, never silent — a refused permission never drops the reminder
  ///
  /// In en, this message translates to:
  /// **'Reminders will arrive within a few minutes of the time you picked. Allow exact alarms for the exact minute.'**
  String get reminderPermissionExactRefusedBody;

  /// Rung 3 action — opens the system exact-alarm screen
  ///
  /// In en, this message translates to:
  /// **'Allow exact alarms'**
  String get reminderPermissionExactRefusedAction;

  /// Permission-ladder card, rung 4. Shown so the ladder is never an ambiguous blank — the patient can tell 'set up correctly' from 'not checked yet'
  ///
  /// In en, this message translates to:
  /// **'Reminders are on'**
  String get reminderPermissionGrantedTitle;

  /// Rung 4 body
  ///
  /// In en, this message translates to:
  /// **'You\'ll be reminded at the times shown above.'**
  String get reminderPermissionGrantedBody;

  /// Permission-ladder rung 5 — no device notification surface here. Reported honestly rather than shown as granted
  ///
  /// In en, this message translates to:
  /// **'Reminders aren\'t available on this device'**
  String get reminderPermissionUnsupportedTitle;

  /// Rung 5 body — what the patient still gets
  ///
  /// In en, this message translates to:
  /// **'You\'ll still see your appointments in the app.'**
  String get reminderPermissionUnsupportedBody;

  /// Debug jump entry 12 (UI-SPEC § Debug Jump-Menu). Opens surface 9 with the D7-23 defaults selected — an account with no reminder_preferences row resolves to {1440, 180}, which is the state this entry exists to show
  ///
  /// In en, this message translates to:
  /// **'Reminder preferences (defaults 24h + 3h)'**
  String get debugScreenReminderPreferences;

  /// Debug jump entry 12b. Same screen; the card's rung is data-gated on real OS permission state (M-007), so the entry carries the exact adb commands that put the device on each rung
  ///
  /// In en, this message translates to:
  /// **'Reminder preferences — PERMISSION LADDER states'**
  String get debugScreenReminderPermissionLadder;

  /// Availability editor title when you are editing your OWN hours (UI-SPEC surface 13)
  ///
  /// In en, this message translates to:
  /// **'Manage availability'**
  String get availabilityTitle;

  /// Availability editor title when a DELEGATE or an admin is editing someone else's calendar. Naming the practitioner is what stops it being ambiguous whose times are being changed
  ///
  /// In en, this message translates to:
  /// **'Manage availability · {name}'**
  String availabilityTitleFor(String name);

  /// The editor's sticky primary button (Copywriting Contract)
  ///
  /// In en, this message translates to:
  /// **'Save availability'**
  String get availabilitySaveCta;

  /// Success after a weekly-hours save
  ///
  /// In en, this message translates to:
  /// **'Availability saved. Patients can book these times now.'**
  String get availabilitySaved;

  /// Retry action on the editor's load-error state
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get availabilityRetry;

  /// Editor load error heading
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your availability'**
  String get availabilityLoadErrorTitle;

  /// Editor load error body
  ///
  /// In en, this message translates to:
  /// **'Check your connection and tap Retry.'**
  String get availabilityLoadErrorBody;

  /// Save error. It says the typed changes are KEPT, because they are (FND-07) — an error that leaves the user unsure whether to retype is worse than the failure
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your availability. Your changes are kept — check your connection and try again.'**
  String get availabilitySaveErrorBody;

  /// Shown when the acting user has no facility, or is a nurse who has not picked a doctor yet. A real state, not a failure
  ///
  /// In en, this message translates to:
  /// **'No calendar selected'**
  String get availabilityNoTargetTitle;

  /// What to do about the no-target state
  ///
  /// In en, this message translates to:
  /// **'Pick a doctor on the Schedule tab first, then come back here.'**
  String get availabilityNoTargetBody;

  /// Section 1 header (UI-SPEC surface 13)
  ///
  /// In en, this message translates to:
  /// **'Weekly hours'**
  String get availabilityWeeklyTitle;

  /// The FIRST of surface 13's three distinct empties — no hours at all
  ///
  /// In en, this message translates to:
  /// **'You haven\'t published any hours yet. Set your weekly hours so patients can book.'**
  String get availabilityNoHoursBody;

  /// What a closed day row collapses to, beside its switch
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get availabilityClosed;

  /// The visible field label the founder required at the design gate — a bare 9:00 AM control is placeholder-only, which the design system forbids
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get availabilityFieldStart;

  /// Visible field label, paired with availabilityFieldStart
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get availabilityFieldEnd;

  /// Visible field label for the D7-02 per-provider slot-length stepper
  ///
  /// In en, this message translates to:
  /// **'Slot length'**
  String get availabilityFieldSlot;

  /// The slot-length stepper's value
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String availabilitySlotMinutes(int minutes);

  /// Tooltip / screen-reader label for the stepper's decrement
  ///
  /// In en, this message translates to:
  /// **'Shorter slots'**
  String get availabilitySlotShorter;

  /// Tooltip / screen-reader label for the stepper's increment
  ///
  /// In en, this message translates to:
  /// **'Longer slots'**
  String get availabilitySlotLonger;

  /// Mirrors the server CHECK (ends_at_local > starts_at_local) so the UI refuses what the server would refuse, instead of surfacing a raw constraint violation
  ///
  /// In en, this message translates to:
  /// **'The end time has to be after the start time.'**
  String get availabilityInvalidWindow;

  /// A weekday can carry several rules (a morning AND an evening clinic). The editor shows ONE window per day, so it says so out loud rather than hiding or overwriting the other
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This day has 1 more session. Editing here changes the first one only.} other{This day has {count} more sessions. Editing here changes the first one only.}}'**
  String availabilityExtraSessions(int count);

  /// The convenience action the founder kept in the approved composition
  ///
  /// In en, this message translates to:
  /// **'Copy Monday to all weekdays'**
  String get availabilityCopyMonday;

  /// The case that must not be fudged (UI-SPEC surface 13). Advisory, not destructive — saving is still allowed
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 appointment is already booked in the hours you just closed.} other{{count} appointments are already booked in the hours you just closed.}}'**
  String availabilityClosedWithBookingsTitle(int count);

  /// States plainly that existing appointments survive. The doctor's intent wins AND the patients' bookings survive
  ///
  /// In en, this message translates to:
  /// **'They are not cancelled — you\'ll see them flagged on your schedule. Closing the hours only stops new bookings.'**
  String get availabilityClosedWithBookingsBody;

  /// The advisory card's status pill
  ///
  /// In en, this message translates to:
  /// **'Already booked'**
  String get availabilityClosedWithBookingsPill;

  /// Opens the provider schedule so the affected appointments can be looked at
  ///
  /// In en, this message translates to:
  /// **'Review them'**
  String get availabilityReviewBookings;

  /// Section 2 header (D7-01b)
  ///
  /// In en, this message translates to:
  /// **'Specific days & holidays'**
  String get availabilityOverridesTitle;

  /// PRINTED in the section, never left implicit — the UI-SPEC is explicit about this
  ///
  /// In en, this message translates to:
  /// **'A date change always wins over your weekly hours.'**
  String get availabilityOverridePrecedence;

  /// The SECOND of surface 13's three distinct empties
  ///
  /// In en, this message translates to:
  /// **'No date changes.'**
  String get availabilityNoOverrides;

  /// Opens the date picker, then the closed / different-hours sheet
  ///
  /// In en, this message translates to:
  /// **'Add a date change'**
  String get availabilityAddDateChange;

  /// An override of kind 'closed' — the day yields no bookable times at all
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get availabilityOverrideClosed;

  /// An override of kind 'custom' — it REPLACES the day's window and slot length
  ///
  /// In en, this message translates to:
  /// **'Different hours'**
  String get availabilityOverrideDifferentHours;

  /// Fallback label for a custom override whose times did not parse
  ///
  /// In en, this message translates to:
  /// **'Different hours'**
  String get availabilityOverrideCustom;

  /// A day's window as two WALL times. Not a range through the shared instant formatter — these carry no date and no zone
  ///
  /// In en, this message translates to:
  /// **'{start} – {end}'**
  String availabilityOverrideHours(String start, String end);

  /// A past-dated override, rendered with the AA-guarded textSecondary token and this marker — never an opacity
  ///
  /// In en, this message translates to:
  /// **'{date} (past)'**
  String availabilityOverridePast(String date);

  /// Clears one override (the 'clear' verb 07-07 added so a mis-entered holiday is undoable)
  ///
  /// In en, this message translates to:
  /// **'Remove this date change'**
  String get availabilityOverrideRemove;

  /// The add-a-date-change sheet's title — the chosen calendar date
  ///
  /// In en, this message translates to:
  /// **'{date}'**
  String availabilityOverrideSheetTitle(String date);

  /// e.g. Eid holiday. Optional — never a mandatory free-text box (the D6-44 precedent)
  ///
  /// In en, this message translates to:
  /// **'Reason (optional)'**
  String get availabilityOverrideReasonLabel;

  /// Commits the override
  ///
  /// In en, this message translates to:
  /// **'Save this date change'**
  String get availabilityOverrideSaveCta;

  /// Explicit safe dismissal, never 'Cancel' — the destructive-confirmation wording rule
  ///
  /// In en, this message translates to:
  /// **'Leave it as it is'**
  String get availabilityOverrideDismiss;

  /// Confirmation title before closing a date that ALREADY has bookings (UI-SPEC Destructive & high-stakes table, D8). Takes the formatted calendar date
  ///
  /// In en, this message translates to:
  /// **'Close {date}?'**
  String availabilityCloseDayTitle(String date);

  /// Confirmation body. States plainly that closing a day is NOT a cancellation, which is why the sheet is not destructive-styled
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 appointment is already booked that day. Closing it stops new bookings — it does not cancel the existing one.} other{{count} appointments are already booked that day. Closing it stops new bookings — it does not cancel the existing ones.}}'**
  String availabilityCloseDayBody(int count);

  /// Confirm label — names the ACTION, never 'OK'
  ///
  /// In en, this message translates to:
  /// **'Close the day'**
  String get availabilityCloseDayConfirm;

  /// Explicit safe dismissal, never 'Cancel' — the destructive-confirmation wording rule, and 'Cancel' next to appointments would read as cancelling them
  ///
  /// In en, this message translates to:
  /// **'Leave it open'**
  String get availabilityCloseDayDismiss;

  /// Success after writing an override
  ///
  /// In en, this message translates to:
  /// **'Date change saved.'**
  String get availabilityOverrideSaved;

  /// Success after clearing an override — says what now governs the day
  ///
  /// In en, this message translates to:
  /// **'Date change removed. Your weekly hours apply again.'**
  String get availabilityOverrideCleared;

  /// Section 3 header (D7-01a)
  ///
  /// In en, this message translates to:
  /// **'Who can edit my times'**
  String get availabilityDelegatesTitle;

  /// The THIRD of surface 13's three distinct empties
  ///
  /// In en, this message translates to:
  /// **'No one else can edit your times.'**
  String get availabilityNoDelegates;

  /// Opens the staff search sheet
  ///
  /// In en, this message translates to:
  /// **'Add someone'**
  String get availabilityAddDelegate;

  /// The staff-search sheet's heading
  ///
  /// In en, this message translates to:
  /// **'Who should be able to edit these times?'**
  String get availabilityAddDelegateTitle;

  /// Deliberately NOT 'your clinic's staff': the shipped search covers clinical staff across the deployment and the delegate RPC imposes no facility restriction either, so a facility-scoped label would claim something neither layer enforces (DF-119)
  ///
  /// In en, this message translates to:
  /// **'Search staff by name'**
  String get availabilityAddDelegateSearchLabel;

  /// States the population the search actually covers
  ///
  /// In en, this message translates to:
  /// **'Doctors, nurses, pharmacists and lab staff'**
  String get availabilityAddDelegateSearchHelper;

  /// The search's own minimum, mirrored so a shorter query is not silently ignored
  ///
  /// In en, this message translates to:
  /// **'Type at least 3 letters of a name.'**
  String get availabilityAddDelegateHint;

  /// Honest empty for the staff search
  ///
  /// In en, this message translates to:
  /// **'No staff member matches \"{query}\".'**
  String availabilityAddDelegateNoMatch(String query);

  /// The staff search failed (it is rate-limited at 120 calls an hour)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t search staff right now. Try again in a moment.'**
  String get availabilityAddDelegateSearchError;

  /// The delegate row's sub-line, per the UI-SPEC's row copy
  ///
  /// In en, this message translates to:
  /// **'added {date}'**
  String availabilityDelegateAddedOn(String date);

  /// A delegate whose account has no display name. A neutral noun, never an invented name
  ///
  /// In en, this message translates to:
  /// **'Staff member'**
  String get availabilityDelegateUnnamed;

  /// Success after granting delegation
  ///
  /// In en, this message translates to:
  /// **'{name} can now edit your times.'**
  String availabilityDelegateAdded(String name);

  /// Success after revoking delegation
  ///
  /// In en, this message translates to:
  /// **'{name} can no longer edit your times.'**
  String availabilityDelegateRemoved(String name);

  /// What a DELEGATE sees instead of Add/Remove. A delegate who could appoint delegates could make their own authority permanent, so the server refuses it and the UI does not offer it
  ///
  /// In en, this message translates to:
  /// **'Only the doctor or a clinic admin can change this list.'**
  String get availabilityDelegateReadOnly;

  /// The one DESTRUCTIVE confirmation on this screen (errorRed). Closing a day is deliberately NOT destructive — it cancels nothing
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String availabilityRemoveDelegateTitle(String name);

  /// Destructive confirmation body (UI-SPEC destructive table)
  ///
  /// In en, this message translates to:
  /// **'They will no longer be able to change your availability. Appointments they already booked are not affected.'**
  String get availabilityRemoveDelegateBody;

  /// The destructive confirm
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get availabilityRemoveDelegateConfirm;

  /// Explicit safe dismissal, never 'Cancel'
  ///
  /// In en, this message translates to:
  /// **'Keep access'**
  String get availabilityRemoveDelegateDismiss;

  /// The permission-denied READ-ONLY state (UI-SPEC surface 13). Neutral and non-blaming — rendered read-only, never as a blank error
  ///
  /// In en, this message translates to:
  /// **'You can\'t edit {name}\'s times. Ask them to add you.'**
  String availabilityDeniedBody(String name);

  /// The same state when the practitioner's name is unknown — a neutral wording rather than an invented name
  ///
  /// In en, this message translates to:
  /// **'You can\'t edit these times. Ask the doctor to add you.'**
  String get availabilityDeniedBodyGeneric;

  /// Weekly-hours day row label
  ///
  /// In en, this message translates to:
  /// **'Monday'**
  String get weekdayMonday;

  /// Weekly-hours day row label
  ///
  /// In en, this message translates to:
  /// **'Tuesday'**
  String get weekdayTuesday;

  /// Weekly-hours day row label
  ///
  /// In en, this message translates to:
  /// **'Wednesday'**
  String get weekdayWednesday;

  /// Weekly-hours day row label
  ///
  /// In en, this message translates to:
  /// **'Thursday'**
  String get weekdayThursday;

  /// Weekly-hours day row label
  ///
  /// In en, this message translates to:
  /// **'Friday'**
  String get weekdayFriday;

  /// Weekly-hours day row label
  ///
  /// In en, this message translates to:
  /// **'Saturday'**
  String get weekdaySaturday;

  /// Weekly-hours day row label
  ///
  /// In en, this message translates to:
  /// **'Sunday'**
  String get weekdaySunday;

  /// Debug jump entry 17
  ///
  /// In en, this message translates to:
  /// **'Manage availability — SELF (hours + override + delegate)'**
  String get debugScreenManageAvailabilitySelf;

  /// Debug jump entry 18
  ///
  /// In en, this message translates to:
  /// **'Manage availability — AS A DELEGATE (the qualified title)'**
  String get debugScreenManageAvailabilityDelegate;

  /// Debug jump entry 19
  ///
  /// In en, this message translates to:
  /// **'Manage availability — PERMISSION DENIED (read-only)'**
  String get debugScreenManageAvailabilityDenied;

  /// Debug jump entry 20
  ///
  /// In en, this message translates to:
  /// **'Staff booking — FORCE-OVERBOOK reason picker'**
  String get debugScreenStaffBookingOverbook;

  /// STAFF booking title (UI-SPEC surface 12). Says WHO it is for, so a receptionist never wonders whether they are booking their own appointment
  ///
  /// In en, this message translates to:
  /// **'Book for a patient'**
  String get staffBookTitle;

  /// Step 0 heading
  ///
  /// In en, this message translates to:
  /// **'Which patient?'**
  String get staffBookPatientHeader;

  /// Opens the SAME QR scan route the Phase-4 lookup screen uses
  ///
  /// In en, this message translates to:
  /// **'Scan health card'**
  String get staffBookScanCta;

  /// Opens the SAME provider-registration route the lookup screen uses
  ///
  /// In en, this message translates to:
  /// **'Register a new patient'**
  String get staffBookRegisterCta;

  /// Honest empty for step 0, with Register as the next step (UI-SPEC surface 12 states)
  ///
  /// In en, this message translates to:
  /// **'No patient matches that CNIC.'**
  String get staffBookPatientNotFound;

  /// Step 0 error heading
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t look up that patient'**
  String get staffBookLookupErrorTitle;

  /// Used when the identity projection carried no name at all. A neutral noun, never an invented name
  ///
  /// In en, this message translates to:
  /// **'This patient'**
  String get staffBookPatientUnnamed;

  /// Commits step 0 and moves to the practitioner step
  ///
  /// In en, this message translates to:
  /// **'Book for this patient'**
  String get staffBookUsePatientCta;

  /// Step 1 heading. A doctor sees their own clinic's list; a nurse or receptionist genuinely has to choose (D7-07)
  ///
  /// In en, this message translates to:
  /// **'Whose calendar?'**
  String get staffBookPractitionerHeader;

  /// Step 1 empty — the facility has nobody publishing hours
  ///
  /// In en, this message translates to:
  /// **'No doctors are taking appointments here yet.'**
  String get staffBookNoPractitioners;

  /// What to do about the step-1 empty
  ///
  /// In en, this message translates to:
  /// **'Publish weekly hours from Manage availability first.'**
  String get staffBookNoPractitionersBody;

  /// The STAFF-only list of occupied windows on the selected day. Each row is the entry to a force-overbook
  ///
  /// In en, this message translates to:
  /// **'Already booked'**
  String get staffBookTakenHeader;

  /// The marker on an occupied row, so it can never read as available
  ///
  /// In en, this message translates to:
  /// **'Booked'**
  String get staffBookTakenMarker;

  /// STAFF-only. Names a wall time the published grid does not offer at all (UI-SPEC surface 12)
  ///
  /// In en, this message translates to:
  /// **'Book outside open times'**
  String get staffBookOutsideCta;

  /// Refuses rather than guessing when no payload has disclosed the facility zone yet. A booking placed an hour or five out is worse than a refusal (Time contract rule 2)
  ///
  /// In en, this message translates to:
  /// **'Open a day with published hours first — we need the clinic\'s time zone to place the appointment.'**
  String get staffBookZoneUnknown;

  /// Success after a force-overbook (UI-SPEC surface 12 ideal state)
  ///
  /// In en, this message translates to:
  /// **'Appointment booked over an existing one. Your reason is on the record.'**
  String get staffBookOverbookSuccess;

  /// Force-overbook, case 1 of 2: another patient holds this exact window. The founder approved splitting the copy into two cases at the design gate
  ///
  /// In en, this message translates to:
  /// **'This time is already booked'**
  String get overbookOccupiedTitle;

  /// Case 1 body (Copywriting Contract, D7-05)
  ///
  /// In en, this message translates to:
  /// **'{when} is taken by another patient. You can still book it — give a reason so it\'s on the record.'**
  String overbookOccupiedBody(String when);

  /// Case 1 pill — matches the case, per the founder's split
  ///
  /// In en, this message translates to:
  /// **'Already booked'**
  String get overbookOccupiedPill;

  /// Force-overbook, case 2 of 2: the practitioner publishes nothing at this time (a closed day, a holiday override, or after hours)
  ///
  /// In en, this message translates to:
  /// **'This time is outside open hours'**
  String get overbookClosedTitle;

  /// Case 2 body. Deliberately different from case 1: nobody else holds the window, the clinic simply is not open
  ///
  /// In en, this message translates to:
  /// **'{when} isn\'t in this doctor\'s published hours. You can still book it — give a reason so it\'s on the record.'**
  String overbookClosedBody(String when);

  /// Case 2 pill
  ///
  /// In en, this message translates to:
  /// **'Outside open times'**
  String get overbookClosedPill;

  /// The coded-reason picker's header (Copywriting Contract)
  ///
  /// In en, this message translates to:
  /// **'Why are you booking over an existing appointment?'**
  String get overbookPickerHeader;

  /// Coded reason 1
  ///
  /// In en, this message translates to:
  /// **'Emergency / urgent case'**
  String get overbookReasonEmergency;

  /// Coded reason 2
  ///
  /// In en, this message translates to:
  /// **'Patient travelled from far'**
  String get overbookReasonTravelledFar;

  /// Coded reason 3
  ///
  /// In en, this message translates to:
  /// **'Doctor approved this addition'**
  String get overbookReasonDoctorApproved;

  /// Coded reason 4
  ///
  /// In en, this message translates to:
  /// **'Follow-up must be same day'**
  String get overbookReasonSameDayFollowUp;

  /// Coded reason 5
  ///
  /// In en, this message translates to:
  /// **'Clinic asked to fit them in'**
  String get overbookReasonClinicRequested;

  /// Coded reason 6. Even 'Other' is a CODE — the note beside it stays optional (the D6-44 precedent: a mandatory free-text box is slower, unsearchable, and gets filled with a full stop)
  ///
  /// In en, this message translates to:
  /// **'Other (add a note)'**
  String get overbookReasonOther;

  /// Coded reason 6 as a RECORDED fact on the staff rail, where 'Other (add a note)' would instruct an action the read-only surface does not offer
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get overbookReasonOtherRecorded;

  /// Surface 8 staff rail: the field label above the recorded overbook reason (D7-05). Staff-only — never rendered on the patient's rail (T-07-33)
  ///
  /// In en, this message translates to:
  /// **'Overbook reason'**
  String get appointmentOverbookReasonLabel;

  /// The OPTIONAL free-text addition. Never mandatory
  ///
  /// In en, this message translates to:
  /// **'Add a note (optional)'**
  String get overbookNoteLabel;

  /// An action that is written down should say it is being written down
  ///
  /// In en, this message translates to:
  /// **'Recorded in the audit log with your name.'**
  String get overbookAuditNote;

  /// Shown when the gated Confirm is TAPPED while still disabled. A disabled primary action that swallows the tap reads as a broken button (the Phase-6 gated-CTA pattern)
  ///
  /// In en, this message translates to:
  /// **'Pick a reason first — it\'s recorded with the booking.'**
  String get overbookGateReason;

  /// The overbook primary. `primary` styling, NEVER errorRed — overbooking is authorised, not destructive
  ///
  /// In en, this message translates to:
  /// **'Book over this time'**
  String get overbookConfirmCta;

  /// Explicit safe dismissal, never 'Cancel'
  ///
  /// In en, this message translates to:
  /// **'Pick a free time'**
  String get overbookDismiss;

  /// The server's overbook_staff_only refusal, said in the caller's terms rather than as a generic failure
  ///
  /// In en, this message translates to:
  /// **'Only clinic staff can book over an existing appointment.'**
  String get overbookRefusedStaffOnly;

  /// The server's overbook_reason_required refusal
  ///
  /// In en, this message translates to:
  /// **'That booking needs a reason. Pick one and try again.'**
  String get overbookRefusedReasonRequired;

  /// Screen-reader HINT on the now-tappable free-window row (DF-116, closed by 07-14). A row that does something has to say so
  ///
  /// In en, this message translates to:
  /// **'Opens booking for this time'**
  String get scheduleFreeWindowTapHint;

  /// No description provided for @staffFacility.
  ///
  /// In en, this message translates to:
  /// **'Facility'**
  String get staffFacility;

  /// No description provided for @staffChooseFacility.
  ///
  /// In en, this message translates to:
  /// **'Choose a facility'**
  String get staffChooseFacility;

  /// No description provided for @staffFacilityReadError.
  ///
  /// In en, this message translates to:
  /// **'Facility list unavailable.'**
  String get staffFacilityReadError;

  /// No description provided for @staffNetworkOpenIncidents.
  ///
  /// In en, this message translates to:
  /// **'Open incidents'**
  String get staffNetworkOpenIncidents;

  /// No description provided for @staffNetworkAccessReviews.
  ///
  /// In en, this message translates to:
  /// **'Emergency access awaiting review'**
  String get staffNetworkAccessReviews;

  /// No description provided for @staffAuditSummaryUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Network audit figures are unavailable.'**
  String get staffAuditSummaryUnavailable;

  /// No description provided for @staffAuditEventsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load the emergency access reviews.'**
  String get staffAuditEventsUnavailable;

  /// No description provided for @staffSettlementUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load settlement batches.'**
  String get staffSettlementUnavailable;

  /// No description provided for @staffNoAuditEvents.
  ///
  /// In en, this message translates to:
  /// **'No emergency access events in the last 30 days.'**
  String get staffNoAuditEvents;

  /// No description provided for @staffAuditReviewError.
  ///
  /// In en, this message translates to:
  /// **'Review could not be saved. Your note is still here.'**
  String get staffAuditReviewError;

  /// No description provided for @staffAuditReviewSaved.
  ///
  /// In en, this message translates to:
  /// **'Review recorded.'**
  String get staffAuditReviewSaved;

  /// No description provided for @staffNoMemberships.
  ///
  /// In en, this message translates to:
  /// **'No facility memberships are linked to this account.'**
  String get staffNoMemberships;

  /// No description provided for @staffMetricUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get staffMetricUnavailable;

  /// No description provided for @staffReviewAccessTitle.
  ///
  /// In en, this message translates to:
  /// **'Review emergency access'**
  String get staffReviewAccessTitle;

  /// No description provided for @staffReviewOutcome.
  ///
  /// In en, this message translates to:
  /// **'Outcome'**
  String get staffReviewOutcome;

  /// No description provided for @staffReviewNote.
  ///
  /// In en, this message translates to:
  /// **'Audit note (at least 10 characters)'**
  String get staffReviewNote;

  /// No description provided for @staffReviewSubmit.
  ///
  /// In en, this message translates to:
  /// **'Submit review'**
  String get staffReviewSubmit;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Find care'**
  String get w13FcTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'First, a safety check'**
  String get w13FcRedFlagsTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Is any of these happening right now?'**
  String get w13FcRedFlagsBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'None of these'**
  String get w13FcNoneOfThese;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get w13FcContinue;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'What is bothering you most?'**
  String get w13FcCategoryTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'0 means no pain or trouble. 10 means the worst you can imagine.'**
  String get w13FcScaleHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Who to see'**
  String get w13FcResultTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Get seen today.'**
  String get w13FcUrgentToday;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Get seen within a week.'**
  String get w13FcSoonWeek;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Book a routine appointment.'**
  String get w13FcRoutine;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'This can usually be looked after at home. See a doctor if it gets worse or doesn\'t get better.'**
  String get w13FcSelfCare;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Find {specialty}'**
  String w13FcFindSpecialist(String specialty);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Find a doctor'**
  String get w13FcFindDoctor;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Find a dentist'**
  String get w13FcFindDentist;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'This is guidance to help you choose where to go, not a diagnosis. If you feel worse, get help straight away.'**
  String get w13FcDisclaimer;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Browse doctors, dentists and clinics'**
  String get w13FcBrowse;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Emergency'**
  String get w13FcEmergencyTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'This needs urgent help now'**
  String get w13FcEmergencyHeadline;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Go to the nearest emergency department now, or call one of these numbers.'**
  String get w13FcEmergencyBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Call {label} ({number})'**
  String w13FcCall(String label, String number);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Don\'t wait for an appointment. If you can, ask someone to stay with you.'**
  String get w13FcEmergencyNoBooking;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Doctors and clinics'**
  String get w13FcResultsTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Name, specialty or service'**
  String get w13FcSearchHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'City or area'**
  String get w13FcCity;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get w13FcKindAll;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Doctors'**
  String get w13FcKindDoctor;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Dentists'**
  String get w13FcKindDentist;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Clinics'**
  String get w13FcKindClinic;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Hospitals'**
  String get w13FcKindHospital;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get w13FcComingSoonTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'The public directory isn\'t switched on yet. You can still book with your own clinic from Appointments.'**
  String get w13FcComingSoonBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get w13FcNoResultsTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Try another name, a nearby city, or fewer filters.'**
  String get w13FcNoResultsBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get w13FcLoadMore;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Available today'**
  String get w13FcNextToday;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Available tomorrow'**
  String get w13FcNextTomorrow;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Available this week'**
  String get w13FcNextWeek;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Available later'**
  String get w13FcNextLater;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'PMDC verified'**
  String get w13FcPmdcVerified;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'PMDC verified · {number}'**
  String w13FcPmdcNumber(String number);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Own practice'**
  String get w13FcSoloPractice;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Fee {amount}'**
  String w13FcFee(String amount);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get w13FcProfileTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Qualifications'**
  String get w13FcQualifications;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Book an appointment'**
  String get w13FcBookTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Book at {place}'**
  String w13FcBookAt(String place);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Online booking isn\'t open for this doctor yet.'**
  String get w13FcNotBookable;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Services'**
  String get w13FcServices;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Departments'**
  String get w13FcDepartments;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Doctors here'**
  String get w13FcDoctorsHere;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Health history'**
  String get w13HhTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Tell your clinic about your health before your visit. Answer what you can. You can skip anything.'**
  String get w13HhIntro;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} sections done'**
  String w13HhProgress(int done, int total);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Reported by you'**
  String get w13HhReportedChip;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Your answers stay marked \"Reported by you\" until a clinician checks them.'**
  String get w13HhReportedNote;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'You are filling this in for someone you care for.'**
  String get w13HhProxyBanner;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'You have sent this to your clinic. You can still update it and send it again.'**
  String get w13HhSubmittedBanner;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Let clinics I visit in future see these answers'**
  String get w13HhShareToggle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Send to my clinic'**
  String get w13HhSubmit;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Send the updated answers'**
  String get w13HhSubmitAgain;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Sent. Your clinic can see it before your visit.'**
  String get w13HhSubmitted;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Add your basic details'**
  String get w13HhAddIdentity;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get w13HhRetry;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get w13HhSave;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Saved.'**
  String get w13HhSaved;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Saved on this phone. It will send when you\'re back online.'**
  String get w13HhQueued;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Skip for now'**
  String get w13HhSkip;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Prefer not to say'**
  String get w13HhDecline;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get w13HhAddItem;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get w13HhRemoveItem;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get w13HhDone;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Nothing added yet.'**
  String get w13HhEmptyItems;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Already checked by your clinic'**
  String get w13HhLockedTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'A clinician has checked these, so you can\'t change them here. Tell your clinic if something is wrong.'**
  String get w13HhLockedNote;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Protected in your Vault'**
  String get w13HhProtected;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Check \"{field}\".'**
  String w13HhCheckField(String field);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Pick a date'**
  String get w13HhPickDate;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get w13HhClear;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Lab tests'**
  String get w13LabTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Tests your doctor ordered'**
  String get w13LabOrdersTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'No tests waiting to be booked.'**
  String get w13LabNoOrders;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Ordered by {name}'**
  String w13LabOrderedBy(String name);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'My lab bookings'**
  String get w13LabBookingsTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'You have no lab bookings.'**
  String get w13LabNoBookings;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Booking lab visits in the app isn\'t switched on yet. Call the lab to book.'**
  String get w13LabBookingOff;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Find a lab'**
  String get w13LabSearchTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Test or lab name'**
  String get w13LabSearchHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Only labs that collect at home'**
  String get w13LabHomeOnly;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get w13LabSearch;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Lab search isn\'t switched on yet.'**
  String get w13LabComingSoonBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Home collection'**
  String get w13LabHomeAvailable;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Requested, waiting for the lab'**
  String get w13LabStRequested;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get w13LabStConfirmed;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Sample collected'**
  String get w13LabStCollected;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get w13LabStCancelled;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Missed'**
  String get w13LabStNoShow;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Visit the lab'**
  String get w13LabModeVisit;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Home collection'**
  String get w13LabModeHome;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'A result needs attention. Contact your doctor today.'**
  String get w13LabPromptCare;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Cancel booking'**
  String get w13LabCancel;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Lab'**
  String get w13LabProfileTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Home collection in {city}: {fee}'**
  String w13LabHomeArea(String city, String fee);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Tests'**
  String get w13LabTestsTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Needs a doctor\'s order'**
  String get w13LabNeedsOrder;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Book'**
  String get w13LabBook;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Book a lab test'**
  String get w13LabBookTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Before the test: {text}'**
  String w13LabPreparation(String text);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'When would you like to go?'**
  String get w13LabWhen;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Pick a day in the next 30 days. The lab will confirm or suggest another time.'**
  String get w13LabWhenHelp;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Pick a time'**
  String get w13LabPickTime;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Choose a time later than now.'**
  String get w13LabPastTime;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'House and street'**
  String get w13LabAddressLine;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Area'**
  String get w13LabArea;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'City'**
  String get w13LabCity;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Phone number for the collector'**
  String get w13LabPhone;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Send booking request'**
  String get w13LabSendRequest;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Request sent'**
  String get w13LabRequestedTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'The lab will confirm your time. You\'ll see the status under My lab bookings.'**
  String get w13LabRequestedBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Find care'**
  String get w13HomeFindCare;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Health history'**
  String get w13HomeHealthHistory;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Lab tests'**
  String get w13HomeLabTests;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Check your connection and try again.'**
  String get w13ErrOffline;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Too many tries. Wait a few minutes, then try again.'**
  String get w13ErrRateLimited;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'This changed on another device. We loaded the latest version. Check it and try again.'**
  String get w13ErrVersionConflict;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Enter the 13-digit number from the CNIC or B-form.'**
  String get w13ErrInvalidIdentifier;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Enter a mobile number like 0300 1234567.'**
  String get w13ErrInvalidPhone;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Add your name, date of birth, sex and mobile number first.'**
  String get w13ErrMinimumIdentity;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'A clinic already registered this ID. Find that record and link it instead.'**
  String get w13ErrExistingRecord;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'That code has expired. Ask for a new one or use reception.'**
  String get w13ErrOtpExpired;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'This step is already done. We\'ve taken you to your next step.'**
  String get w13ErrIllegalTransition;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Some answers need checking. Look at the highlighted fields and try again.'**
  String get w13ErrInvalidInput;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Describe it in your own words, or pick it from the list.'**
  String get w13ErrDescriptionRequired;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'This isn\'t switched on yet. Please try again later.'**
  String get w13ErrFeatureOff;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t find that page. It may no longer be listed.'**
  String get w13ErrListingNotFound;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'This test needs a doctor\'s order. Book a doctor first.'**
  String get w13ErrOrderRequired;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Booking this test without a doctor\'s order isn\'t available yet.'**
  String get w13ErrSelfOrderOff;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'This lab doesn\'t collect samples at home in your area. Choose a lab visit.'**
  String get w13ErrHomeCollectionUnavailable;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Add your address for home collection.'**
  String get w13ErrAddressRequired;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'This booking can no longer be cancelled here. Call the lab.'**
  String get w13ErrBookingNotCancellable;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Only a new doctor or dentist account waiting for checks can send this.'**
  String get w13ErrNotPendingPractitioner;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Add at least one PMDC specialty.'**
  String get w13ErrSpecialtyRequired;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'A dental practice needs at least one dental specialty.'**
  String get w13ErrDentalSpecialtyRequired;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'A medical practice needs at least one medical specialty.'**
  String get w13ErrMedicalSpecialtyRequired;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Add the degree, institution, year and certificate for each specialty, plus your PMDC certificate and degree.'**
  String get w13ErrQualificationEvidence;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Enter your PMDC number exactly as it is printed, for example 12345-P.'**
  String get w13ErrRegistrationNumber;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'You already have an application being checked.'**
  String get w13ErrDuplicateRequest;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'That file is too big. Use a file under 10 MB.'**
  String get w13ErrFileTooLarge;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Use a PDF, JPG, PNG or WebP file.'**
  String get w13ErrUnsupportedFile;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'You can\'t do this from this account. Sign in again, or ask the clinic.'**
  String get w13ErrNotAuthorized;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get w13ErrGeneric;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get w13FieldRequired;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Save and continue'**
  String get w13SaveContinue;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Set up your profile'**
  String get w13WelcomeAppBar;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Step {n} of {total}'**
  String w13WelcomeStepOf(int n, int total);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t load your setup progress. Go back and try again.'**
  String get w13WelcomeLoadFailed;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Not now, take me to my home page'**
  String get w13WelcomeNotNow;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Your clinic record is now linked to this account.'**
  String get w13WelcomeLinked;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Have you been to a Wumi clinic before?'**
  String get w13WelcomeQuestionTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'If a clinic already registered you, we can link that record to this account.'**
  String get w13WelcomeQuestionBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Yes, I have'**
  String get w13WelcomeAnswerYes;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Find my record'**
  String get w13WelcomeAnswerYesHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'I\'m not sure'**
  String get w13WelcomeAnswerNotSure;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Check if a clinic registered me'**
  String get w13WelcomeAnswerNotSureHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'No, this is my first time'**
  String get w13WelcomeAnswerNo;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Set up my profile'**
  String get w13WelcomeAnswerNoHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Find your clinic record'**
  String get w13WelcomeFindTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Let\'s check if a clinic registered you'**
  String get w13WelcomeFindNotSureTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Enter the CNIC or B-form number the clinic used.'**
  String get w13WelcomeFindBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'CNIC or B-form number'**
  String get w13WelcomeIdentifierLabel;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'13 digits, with or without dashes'**
  String get w13WelcomeIdentifierHelper;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Why we ask for your CNIC'**
  String get w13WelcomeWhyCnic;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Clinics register patients by CNIC. We only show part of a record we find, and a CNIC alone never links it. You also need the clinic code, or reception checks your ID.'**
  String get w13WelcomeWhyCnicBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get w13WelcomeFindCta;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Is this you?'**
  String get w13WelcomeConfirmTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Name initials'**
  String get w13WelcomeMaskedInitials;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Year of birth'**
  String get w13WelcomeMaskedBirthYear;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'ID number'**
  String get w13WelcomeMaskedId;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Not shown'**
  String get w13WelcomeNotShown;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'To keep records safe, you need one more check before we link it.'**
  String get w13WelcomeConfirmBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Yes, I have my clinic code'**
  String get w13WelcomeHaveCode;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'The 6-digit code on the slip from your clinic'**
  String get w13WelcomeHaveCodeHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Yes, but I don\'t have a code'**
  String get w13WelcomeNoCode;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Lost it or never got one'**
  String get w13WelcomeNoCodeHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'No, this isn\'t me'**
  String get w13WelcomeNotMe;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Set up my own profile instead'**
  String get w13WelcomeNotMeHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Enter your clinic code'**
  String get w13WelcomeCodeTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'It\'s the 6-digit code on the slip your clinic gave you.'**
  String get w13WelcomeCodeBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Clinic code'**
  String get w13WelcomeCodeLabel;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Link my record'**
  String get w13WelcomeLinkCta;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'That code didn\'t match. Check it and try again. After too many tries, reception will need to help.'**
  String get w13WelcomeWrongCode;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'I don\'t have my code'**
  String get w13WelcomeNoCodeLink;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'No code? We can still link it'**
  String get w13WelcomeLostTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Choose how you\'d like to prove the record is yours.'**
  String get w13WelcomeLostBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Send a code to the phone my clinic has'**
  String get w13WelcomeOtpOption;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Only if the clinic checked your phone number'**
  String get w13WelcomeOtpOptionHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Verify me at reception'**
  String get w13WelcomeDeskOption;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Bring your original CNIC to your next visit'**
  String get w13WelcomeDeskOptionHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Enter the code we sent'**
  String get w13WelcomeOtpTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'We sent a 6-digit code to the phone your clinic has. It works for 10 minutes.'**
  String get w13WelcomeOtpBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'One-time code'**
  String get w13WelcomeOtpLabel;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Reception will link your record'**
  String get w13WelcomeDeskTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'At your next visit:'**
  String get w13WelcomeDeskLead;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Tell reception you want to link your Wumi account.'**
  String get w13WelcomeDesk1;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Show your original CNIC (not a photocopy).'**
  String get w13WelcomeDesk2;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Once they check it, your visits and health card appear here.'**
  String get w13WelcomeDesk3;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Go to my home page'**
  String get w13WelcomeGoHome;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Start over instead'**
  String get w13WelcomeStartOver;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'How would you like to set up your profile?'**
  String get w13WelcomeSetupTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Your health history helps your doctor. You can add it now or at your first visit.'**
  String get w13WelcomeSetupBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Set it up now'**
  String get w13WelcomeSelfOnboard;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'About 10 to 15 minutes. Save and continue any time.'**
  String get w13WelcomeSelfOnboardHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'My doctor will help me at my first visit'**
  String get w13WelcomeDefer;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'We only need a few basic details now.'**
  String get w13WelcomeDeferHint;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Search for my clinic record again'**
  String get w13WelcomeSearchAgain;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t find a clinic record to link. You can still set up your profile now, or let your doctor help at your first visit.'**
  String get w13WelcomeNoticeNoMatch;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Thanks for telling us. That record stays private. Let\'s set up your own profile.'**
  String get w13WelcomeNoticeNotMe;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'It looks like a clinic already created a record for you. Find it here and link it to your account.'**
  String get w13WelcomeNoticeExistingRecord;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'We can\'t send a code for this record. Reception can check your ID and link it instead.'**
  String get w13WelcomeNoticeOtpUnavailable;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'For your safety, this record can now only be linked at reception, after they check your original ID.'**
  String get w13WelcomeNoticeLocked;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'This record can\'t be linked online. Reception can check your ID and link it for you.'**
  String get w13WelcomeNoticeCannotLink;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'A few basic details'**
  String get w13WelcomeIdentityTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Clinics need these to know it\'s you.'**
  String get w13WelcomeIdentityBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'First name'**
  String get w13WelcomeGivenName;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Family name'**
  String get w13WelcomeFamilyName;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'ID document'**
  String get w13WelcomeIdDocument;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'CNIC'**
  String get w13WelcomeIdCnic;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'B-form (for a child)'**
  String get w13WelcomeIdBform;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Passport'**
  String get w13WelcomeIdPassport;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'I don\'t have one yet'**
  String get w13WelcomeIdNone;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'ID number'**
  String get w13WelcomeIdNumber;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Why not?'**
  String get w13WelcomeNoIdReason;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'My CNIC has not been issued yet'**
  String get w13NoIdNotIssued;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'This is a child without a B-form yet'**
  String get w13NoIdChild;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'My ID is lost or expired'**
  String get w13NoIdLost;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'I will show my ID at my visit'**
  String get w13NoIdShowAtVisit;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Next: your health history'**
  String get w13WelcomeIntakeTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Tell us about allergies, medicines, past illnesses and your family. It takes about 10 to 15 minutes, and every section saves as you go.'**
  String get w13WelcomeIntakeBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Start my health history'**
  String get w13WelcomeIntakeCta;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'You\'re all set for now'**
  String get w13WelcomeWaitingTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Your doctor or reception will help you add your health history at your first visit. You can book a visit now.'**
  String get w13WelcomeWaitingBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Find a doctor and book a visit'**
  String get w13WelcomeBookVisit;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Profile setup progress'**
  String get w13WelcomeProgressLabel;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Set up your health profile'**
  String get w13CardStartTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Answer one question to get started.'**
  String get w13CardStartBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get w13CardStart;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get w13CardContinue;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Find your clinic record'**
  String get w13CardFindTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Enter your CNIC to look for the record your clinic made.'**
  String get w13CardFindBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Is this your record?'**
  String get w13CardConfirmTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Check the record we found and link it to your account.'**
  String get w13CardConfirmBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Link your clinic record'**
  String get w13CardCodeTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Enter the code your clinic gave you.'**
  String get w13CardCodeBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Enter code'**
  String get w13CardEnterCode;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Enter your one-time code'**
  String get w13CardOtpTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'We sent a code to the phone your clinic has.'**
  String get w13CardOtpBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Bring your original CNIC to your next visit.'**
  String get w13CardDeskBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'What to bring'**
  String get w13CardWhatToBring;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Choose to do it now or with your doctor.'**
  String get w13CardChooseBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Add your basic details'**
  String get w13CardIdentityTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Name, date of birth and phone number.'**
  String get w13CardIdentityBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Add your health history'**
  String get w13CardIntakeTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'About 10 to 15 minutes. Save and come back any time.'**
  String get w13CardIntakeBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Your doctor will help you finish'**
  String get w13CardWaitingTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'We\'ll complete your health history at your first visit.'**
  String get w13CardWaitingBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get w13CardDetails;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Doctor (solo practice)'**
  String get w13RegDoctorSolo;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Dentist (solo practice)'**
  String get w13RegDentistSolo;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'After you confirm your email, you\'ll upload your PMDC certificate and degree. A reviewer checks them before patients can book you.'**
  String get w13RegSoloNote;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Practice verification'**
  String get w13PoTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Before patients can book you, a Wumi reviewer checks your PMDC registration and qualifications.'**
  String get w13PoIntro;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Your documents are with the reviewer. Check the status for updates.'**
  String get w13PoAlreadySent;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Doctor'**
  String get w13PoTypeMedical;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Dentist'**
  String get w13PoTypeDental;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'PMDC registration number'**
  String get w13PoPmdcNumber;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Exactly as printed, for example 12345-P'**
  String get w13PoPmdcHelp;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Registration type'**
  String get w13PoCategory;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Full'**
  String get w13PoCatFull;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Permanent'**
  String get w13PoCatPermanent;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Temporary'**
  String get w13PoCatTemporary;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Your name as on the PMDC register'**
  String get w13PoNameOnRegister;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Father\'s name on the register (optional)'**
  String get w13PoFatherName;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Your CNIC number (13 digits)'**
  String get w13PoCnic;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Used only to check against the PMDC register.'**
  String get w13PoCnicNote;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Your PMDC specialties (up to 5)'**
  String get w13PoSpecialties;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Qualification for {name}'**
  String w13PoQualificationFor(String name);

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Degree (for example FCPS)'**
  String get w13PoDegree;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Institution'**
  String get w13PoInstitution;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Year awarded'**
  String get w13PoYear;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Certificate'**
  String get w13PoCertificate;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get w13PoDocsTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'PDF, JPG, PNG or WebP, up to 10 MB each.'**
  String get w13PoFileTypes;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'PMDC certificate'**
  String get w13PoDocPmdc;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Basic degree (MBBS)'**
  String get w13PoDocDegree;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Basic degree (BDS)'**
  String get w13PoDocDegreeDental;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'CNIC front (optional)'**
  String get w13PoDocCnicFront;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'CNIC back (optional)'**
  String get w13PoDocCnicBack;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Practice photo (optional)'**
  String get w13PoDocPhoto;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get w13PoUpload;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get w13PoReplace;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get w13PoRequired;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Fill in the highlighted fields and upload the required documents.'**
  String get w13PoMissing;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Send for review'**
  String get w13PoSubmit;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Verification status'**
  String get w13PoStatusTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Reviewer\'s note'**
  String get w13PoReviewerNote;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Send your documents'**
  String get w13PoContinueForm;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Send the update'**
  String get w13PoSendUpdate;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get w13PoRefresh;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Send your documents'**
  String get w13PoStNotStartedTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Add your PMDC details and documents to start.'**
  String get w13PoStNotStartedBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Sent for review'**
  String get w13PoStSubmittedTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'A Wumi reviewer will check your registration. Come back here to see the result.'**
  String get w13PoStSubmittedBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Being checked'**
  String get w13PoStInReviewTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'A reviewer is checking your registration now.'**
  String get w13PoStInReviewBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'We need more information'**
  String get w13PoStNeedsInfoTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Read the reviewer\'s note, then send the update.'**
  String get w13PoStNeedsInfoBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'You\'re verified'**
  String get w13PoStApprovedTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Finish setting up your practice: hours, fee, services and your public profile.'**
  String get w13PoStApprovedBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Not approved'**
  String get w13PoStRejectedTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Read the reason below. Contact Wumi support if you think this is wrong.'**
  String get w13PoStRejectedBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Practice suspended'**
  String get w13PoStSuspendedTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Patients can\'t book you right now. Read the reason below and contact Wumi support.'**
  String get w13PoStSuspendedBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Registration expired'**
  String get w13PoStExpiredTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Your PMDC registration has expired on our records. Contact Wumi support to renew it.'**
  String get w13PoStExpiredBody;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Practice setup'**
  String get w13PoSetupTitle;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Practice name and address'**
  String get w13PoSetupPractice;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Opening hours'**
  String get w13PoSetupHours;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Fee and consultation types'**
  String get w13PoSetupFee;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Services'**
  String get w13PoSetupServices;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Public profile'**
  String get w13PoSetupProfile;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Send profile for publishing'**
  String get w13PoSetupPublish;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Open practice setup on the web'**
  String get w13PoOpenWebSetup;

  /// Wave 13 (Track 7)
  ///
  /// In en, this message translates to:
  /// **'Practice setup is on the Wumi website. Sign in there with this account and open Practice setup.'**
  String get w13PoWebSetupHint;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ur'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ur':
      return AppLocalizationsUr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
