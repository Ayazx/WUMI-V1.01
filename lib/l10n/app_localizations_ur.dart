// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Urdu (`ur`).
class AppLocalizationsUr extends AppLocalizations {
  AppLocalizationsUr([String locale = 'ur']) : super(locale);

  @override
  String get appName => 'Wumi Health';

  @override
  String get appTitle => 'Wumi Health';

  @override
  String get debugMenuTitle => 'Developer Debug Menu';

  @override
  String get debugMenuSubtitle => 'Select a role to jump to its shell';

  @override
  String get rolePatient => 'Patient';

  @override
  String get roleDoctor => 'Doctor';

  @override
  String get roleNurse => 'Nurse';

  @override
  String get roleLab => 'Lab Technician';

  @override
  String get rolePharmacist => 'Pharmacist';

  @override
  String get roleAdmin => 'Admin';

  @override
  String get roleSuperAdmin => 'Super Admin';

  @override
  String get jumpToScreen => 'Jump to screen';

  @override
  String pendingActions(int count) {
    return 'Pending actions: $count';
  }

  @override
  String get homeTitle => 'Home';

  @override
  String get darkModeToggle => 'Toggle dark mode';

  @override
  String get outboxDemoTitle => 'Outbox Demonstrator';

  @override
  String get outboxEnqueueAction => 'Enqueue test action';

  @override
  String outboxPendingCount(int count) {
    return 'Pending: $count';
  }

  @override
  String get outboxSimulateOffline => 'Simulate offline';

  @override
  String get seedAccountsTitle => 'Seed Accounts';

  @override
  String get debugMenuThemeTitle => 'Theme Variant';

  @override
  String get themeWumiHealth => 'Clinic Paper / Lagoon Ink';

  @override
  String get homeCareTeam => 'Messages, referrals and care plans';

  @override
  String get homeHealthDocuments => 'Health insights and documents';

  @override
  String get homeFamilyMedicines => 'Family care and medicines';

  @override
  String get homeRecentOverview => 'Recent health records';

  @override
  String get themeSkyClinical => 'Sky Clinical';

  @override
  String get themeTealNavyGold => 'Teal · Navy · Gold';

  @override
  String get themeCyanPeach => 'Cyan · Peach';

  @override
  String get authSignIn => 'Sign in';

  @override
  String get authCreateAccount => 'Create account';

  @override
  String get authForgotPassword => 'Forgot password?';

  @override
  String get authResetPassword => 'Reset password';

  @override
  String get authVerifyEmail => 'Verify your email';

  @override
  String get authEmailCode => 'Verification code';

  @override
  String get authVerify => 'Verify';

  @override
  String get authResendCode => 'Resend code';

  @override
  String authResendIn(int seconds) {
    return 'Resend in ${seconds}s';
  }

  @override
  String get authAwaitingApproval => 'Awaiting approval';

  @override
  String get authAwaitingApprovalBody =>
      'Your account is pending review by an administrator. You\'ll get access as soon as it\'s approved.';

  @override
  String get authStaffCodeField => 'Staff registration code';

  @override
  String get authStaffCodeHelper =>
      'If your organization gave you a code, enter it to join with the right role.';

  @override
  String get authConsentLabel => 'I agree to the processing of my health data';

  @override
  String get authConsentLink => 'Privacy notice';

  @override
  String get authSignOut => 'Sign out';

  @override
  String get authSignOutConfirm => 'Sign out?';

  @override
  String get authSignOutConfirmBody =>
      'You\'ll need to sign in again to access your records.';

  @override
  String get authSignOutCTA => 'Sign out';

  @override
  String get authInvalidCredentials => 'Invalid email or password.';

  @override
  String get authTooManyAttempts =>
      'Too many attempts. Please try again later.';

  @override
  String get authCodeIncorrect =>
      'That code isn\'t correct. Please check and try again.';

  @override
  String get authCheckEmail => 'Check your email for a verification link.';

  @override
  String get authWelcomeBack => 'Welcome back';

  @override
  String get authEmailLabel => 'Email';

  @override
  String get authPasswordLabel => 'Password';

  @override
  String get authConfirmPasswordLabel => 'Confirm password';

  @override
  String get authShowPassword => 'Show password';

  @override
  String get authHidePassword => 'Hide password';

  @override
  String get authNewHereCreateAccount => 'New here? Create an account';

  @override
  String authLockedOut(String duration) {
    return 'Too many attempts. Try again in $duration, or reset your password.';
  }

  @override
  String get authOfflineSignIn => 'You\'re offline — connect to sign in.';

  @override
  String get authEmailRequired => 'Enter your email.';

  @override
  String get authEmailInvalid => 'Enter a valid email address.';

  @override
  String get authPasswordRequired => 'Enter your password.';

  @override
  String get authCreateAccountTitle => 'Create your account';

  @override
  String get authPathPatient => 'Patient';

  @override
  String get authPathStaffCode => 'I have a staff code';

  @override
  String get authPathStaffRequest => 'Request staff access';

  @override
  String get authStaffCodeHelperShort => 'Issued by your facility admin.';

  @override
  String get authStaffRequestNote => 'An admin will review your request.';

  @override
  String get authCodeFormatInvalid => 'That doesn\'t look like a valid code.';

  @override
  String get authCodeRejected =>
      'That code isn\'t valid for your email or selected role, or it\'s expired or already used.';

  @override
  String get authRoleSelectLabel => 'I am a…';

  @override
  String get authRoleSelectHint => 'Select your role';

  @override
  String get authRoleOther => 'Other';

  @override
  String get authRoleSelectRequired => 'Please select your role.';

  @override
  String get authHaveCodeQuestion => 'Do you have a registration code?';

  @override
  String get authHaveCodeYes => 'Yes, I have a code';

  @override
  String get authHaveCodeNo => 'No — request approval';

  @override
  String get authOtherRoleLabel => 'Describe your role';

  @override
  String get authOtherRoleHelper =>
      'Required — an admin reviews this to assign your role.';

  @override
  String get authOtherRoleRequired =>
      'Please describe your role so an admin can review it.';

  @override
  String get authEmailAlreadyRegistered => 'This email is already registered.';

  @override
  String get authLogInInstead => 'Log in instead';

  @override
  String get authSignupFailedGeneric =>
      'Couldn\'t create the account. Please try again later.';

  @override
  String get authConfirmPasswordMismatch => 'Passwords don\'t match.';

  @override
  String get authConsentRequired =>
      'Please accept the privacy notice to continue.';

  @override
  String get authCheckEmailTitle => 'Check your email';

  @override
  String authCheckEmailBody(String email) {
    return 'We sent a 6-digit code to $email. Enter it below to verify your account.';
  }

  @override
  String authResetCodeSentBody(String email) {
    return 'If an account exists for $email, we\'ve sent a 6-digit code. Enter it below with your new password.';
  }

  @override
  String get authVerificationCodeLabel => 'Verification code';

  @override
  String get authOtpExpiredOrWrong =>
      'That code is incorrect or has expired. Check your email or resend a new code.';

  @override
  String authDevOtp(String code) {
    return 'Dev OTP: $code';
  }

  @override
  String get authResetTitle => 'Reset your password';

  @override
  String get authResetBody =>
      'Enter your email and we\'ll send a 6-digit reset code.';

  @override
  String get authSendResetCode => 'Send reset code';

  @override
  String get authBackToSignIn => 'Back to sign in';

  @override
  String authResetRateLimited(int seconds) {
    return 'Please wait ${seconds}s before requesting another reset.';
  }

  @override
  String get authSetNewPasswordTitle => 'Set a new password';

  @override
  String get authNewPasswordLabel => 'New password';

  @override
  String get authUpdatePassword => 'Update password';

  @override
  String get authPasswordUpdated => 'Password updated. You can sign in now.';

  @override
  String get authStrengthTooWeak => 'Too weak';

  @override
  String get authStrengthWeak => 'Weak';

  @override
  String get authStrengthFair => 'Fair';

  @override
  String get authStrengthGood => 'Good';

  @override
  String get authStrengthStrong => 'Strong';

  @override
  String authStrengthAnnounce(String label) {
    return 'Password strength: $label';
  }

  @override
  String get authStrengthHelper => 'Use 8+ characters. Longer is stronger.';

  @override
  String get authStrengthTooWeakToSubmit =>
      'Choose a stronger password to continue.';

  @override
  String get authPwRequirementsTitle => 'Your password needs:';

  @override
  String get authPwReqMinLength => 'At least 8 characters';

  @override
  String get authPwReqLower => 'A lowercase letter (a–z)';

  @override
  String get authPwReqUpper => 'An uppercase letter (A–Z)';

  @override
  String get authPwReqDigit => 'A number (0–9)';

  @override
  String get authPwReqSpecial => 'A symbol (e.g. ! @ # \$ %)';

  @override
  String get authPwReqMet => 'met';

  @override
  String get authPwReqUnmet => 'not met yet';

  @override
  String get authPwReqNotMet =>
      'Your password doesn\'t meet all the requirements yet.';

  @override
  String get authAwaitingApprovalTitle => 'Almost there';

  @override
  String get authAwaitingApprovalBodyDetail =>
      'Your account is verified and waiting for an admin to approve your staff access. We\'ll let you know as soon as it\'s active.';

  @override
  String authSignedInAs(String email) {
    return 'Signed in as $email';
  }

  @override
  String get authLogOut => 'Log out';

  @override
  String get authLogOutConfirmBody =>
      'Log out of Wumi Health? You\'ll need to sign in again.';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get stepUpTitle => 'Confirm it\'s you';

  @override
  String get stepUpReasonOverride =>
      'Verify your identity to change permissions.';

  @override
  String get stepUpUseBiometrics => 'Use biometrics';

  @override
  String get stepUpUsePassword => 'Use password instead';

  @override
  String get stepUpConfirm => 'Confirm';

  @override
  String get stepUpFailed =>
      'Couldn\'t verify — try again or use your password.';

  @override
  String get stepUpCancel => 'Cancel';

  @override
  String get securityStepUpReason =>
      'Verify your identity to change security settings.';

  @override
  String get adminUsersTitle => 'Users';

  @override
  String get adminUsersSearchHint => 'Search by name or email';

  @override
  String get adminFilterRole => 'Role';

  @override
  String get adminFilterStatus => 'Status';

  @override
  String get adminFilterAll => 'All';

  @override
  String get adminStatusActive => 'Active';

  @override
  String get adminStatusPending => 'Pending';

  @override
  String get adminUsersEmpty => 'No users match.';

  @override
  String get adminUsersEmptyFacility => 'No staff added to your facility yet.';

  @override
  String get adminNoAccess => 'You don\'t have access to user management.';

  @override
  String get adminGenericError => 'Something went wrong. Please try again.';

  @override
  String get adminRetry => 'Retry';

  @override
  String get adminManageAccess => 'Manage access';

  @override
  String get adminPermissionsSection => 'Permissions';

  @override
  String get adminPermInherited => 'Inherited';

  @override
  String get adminPermGranted => 'Granted';

  @override
  String get adminPermDenied => 'Denied';

  @override
  String get adminSaveChanges => 'Save changes';

  @override
  String get adminPermDisabledHelper =>
      'You can\'t change a permission you don\'t hold.';

  @override
  String get adminAccessUpdated => 'Access updated. Changes apply immediately.';

  @override
  String get adminSaveRejected =>
      'You don\'t have authority to make that change.';

  @override
  String get adminApprove => 'Approve';

  @override
  String get adminApproveConfirm => 'Approve this staff account?';

  @override
  String get adminApproved => 'Staff account approved.';

  @override
  String get adminRequestedRole => 'Requested role';

  @override
  String get adminRoleRequestReason => 'Their note';

  @override
  String get adminAssignRoleLabel => 'Assign role';

  @override
  String get adminApproveAssign => 'Approve & assign role';

  @override
  String adminApproveAssignConfirm(String role) {
    return 'Approve this account as $role?';
  }

  @override
  String adminDenyConfirm(String permission, String user) {
    return 'Deny $permission for $user? They\'ll lose this access immediately.';
  }

  @override
  String get adminConfirm => 'Confirm';

  @override
  String get adminCancel => 'Cancel';

  @override
  String get adminPermCatalogTitle => 'Roles & permissions';

  @override
  String get adminPermCatalogSubtitle =>
      'What each role can do by default. Per-user changes are made on a user\'s profile.';

  @override
  String get adminPermCatalogReadOnlyNote =>
      'Read-only — custom roles arrive later.';

  @override
  String get adminPermCatalogNoneForRole => 'No default permissions.';

  @override
  String get roleLabPatient => 'Patient';

  @override
  String get roleLabDoctor => 'Doctor';

  @override
  String get roleLabNurse => 'Nurse';

  @override
  String get roleLabLabTechnician => 'Lab Technician';

  @override
  String get roleLabLabAdmin => 'Lab Admin';

  @override
  String get roleLabPharmacist => 'Pharmacist';

  @override
  String get roleLabClinicAdmin => 'Clinic Admin';

  @override
  String get roleLabHospitalAdmin => 'Hospital Admin';

  @override
  String get roleLabSuperAdmin => 'Super Admin';

  @override
  String get debugScreenLogin => 'Login';

  @override
  String get debugScreenRegister => 'Register';

  @override
  String get debugScreenVerifyEmail => 'Verify email';

  @override
  String get debugScreenForgotPassword => 'Forgot password';

  @override
  String get debugScreenResetPassword => 'Reset password';

  @override
  String get debugScreenAwaitingApproval => 'Awaiting approval';

  @override
  String get debugScreenAdminUsers => 'Admin · Users list';

  @override
  String get debugScreenAdminUserDetail => 'Admin · User detail';

  @override
  String get debugScreenAdminPermCatalog => 'Admin · Permission catalog';

  @override
  String get debugScreensSection => 'Auth & admin screens';

  @override
  String shellGreeting(String firstName) {
    return 'Hello, $firstName';
  }

  @override
  String get shellComingSoon => 'Coming soon';

  @override
  String get shellSoonPill => 'Soon';

  @override
  String get shellQuickActions => 'Quick actions';

  @override
  String get navHome => 'Home';

  @override
  String get navHealth => 'Health';

  @override
  String get navRecords => 'Records';

  @override
  String get navProfile => 'Profile';

  @override
  String get navPatients => 'Patients';

  @override
  String get navTasks => 'Tasks';

  @override
  String get navResults => 'Results';

  @override
  String get navPrescriptions => 'Prescriptions';

  @override
  String get navAuthz => 'Authz';

  @override
  String get navSettings => 'Settings';

  @override
  String get navUsers => 'Users';

  @override
  String get navAudit => 'Audit';

  @override
  String get patientStatVisits => 'Visits';

  @override
  String get patientStatReports => 'Reports';

  @override
  String get patientStatMeds => 'Meds';

  @override
  String get patientTimelineTitle => 'Your timeline';

  @override
  String get patientTimelineHelper => 'Starts at your first visit.';

  @override
  String get patientActionFindCare => 'Find care';

  @override
  String get patientActionReports => 'My reports';

  @override
  String get patientActionAppointments => 'Book appointment';

  @override
  String get patientActionMedications => 'Medications';

  @override
  String get patientActionViewRecords => 'View records';

  @override
  String get patientActionHealthCard => 'Health card';

  @override
  String get homeRecentActivityHeading => 'Recent activity';

  @override
  String get homeRecentActivitySeeAll => 'See all';

  @override
  String get homeRecentActivityError => 'Couldn\'t load your recent activity.';

  @override
  String get homeRecentActivityEmptyBody =>
      'When you visit a clinic, get a test, or add a note, it appears here.';

  @override
  String get healthCardTitle => 'Health card';

  @override
  String get healthCardComingSoon => 'Your health card is being prepared';

  @override
  String get healthCardPhaseTwoNote =>
      'Full QR health card and CNIC linking will be available in a future update.';

  @override
  String get healthCardAppIdPlaceholder => 'App ID ····';

  @override
  String get healthCardAppIdLabel => 'App ID';

  @override
  String get healthCardOfflinePill => 'Available offline';

  @override
  String get healthCardPrivacyLine =>
      'Your card holds only a secure code — never your medical data.';

  @override
  String get healthCardRegenerateCta => 'Regenerate card';

  @override
  String get healthCardRegenerateConfirmTitle => 'Regenerate your card?';

  @override
  String get healthCardRegenerateConfirmBody =>
      'Your current QR code will stop working — reprint or reshare it after.';

  @override
  String get healthCardRegenerateSuccess =>
      'New card ready. Your old QR code no longer works.';

  @override
  String get healthCardRegenerateError =>
      'Something went wrong regenerating your card. Please try again.';

  @override
  String get healthCardEmptyTitle => 'Your health card is almost ready';

  @override
  String get healthCardEmptyBody =>
      'Add your ID and details to activate your card.';

  @override
  String get healthCardEmptyCta => 'Finish setting up your record';

  @override
  String get healthCardQrSemanticsLabel =>
      'QR code for your health card. Scan to look up your record.';

  @override
  String get healthCardCancel => 'Cancel';

  @override
  String get recordsEmptyTitle => 'No records yet';

  @override
  String get recordsEmptyBody =>
      'Your records will appear here as you visit providers.';

  @override
  String get profileTitle => 'Profile';

  @override
  String get profileLinkSecurity => 'Security';

  @override
  String get profileLinkAppearance => 'Appearance';

  @override
  String get profileHubMedicalInfo => 'Medical info';

  @override
  String get profileHubEditProfile => 'Edit profile';

  @override
  String get profileHubManageAccess => 'Manage access';

  @override
  String get profileHubAccessHistory => 'Access history';

  @override
  String get profileHubVault => 'Vault';

  @override
  String get profileHubVaultProtected => 'Protected';

  @override
  String get profileHubSettings => 'Settings';

  @override
  String get profileEditTitle => 'Edit profile';

  @override
  String get profileEditLoadError =>
      'Couldn\'t load your profile. Check your connection and tap Retry.';

  @override
  String get profileEditRetry => 'Retry';

  @override
  String get profileEditSaved => 'Saved.';

  @override
  String get profileEditQueuedOffline =>
      'You\'re offline — your change is saved and will sync when you\'re back online.';

  @override
  String get profileEditSaveError =>
      'Couldn\'t save your change. Check your connection and try again.';

  @override
  String get profileEditEmergencyContact => 'Emergency contact';

  @override
  String get profileEditEmergencyContactHelp =>
      'Who should we contact in an emergency? You can change this anytime.';

  @override
  String get profileEditEcNameLabel => 'Contact name';

  @override
  String get profileEditEcPhoneLabel => 'Contact phone';

  @override
  String get profileEditEcNameRequired =>
      'Add a name for this contact, or clear the phone number.';

  @override
  String get profileEditSaveChanges => 'Save changes';

  @override
  String get profileEditContactMethods => 'Contact methods';

  @override
  String get profileEditEmailLabel => 'Email';

  @override
  String get profileEditPhoneLabel => 'Account phone';

  @override
  String get profileEditBothInboxes =>
      'Check both your current and new inboxes. Follow the confirmation links if provided, then check the email change here.';

  @override
  String get profileEditCheckEmail => 'Check email change';

  @override
  String get profileEditNotSet => 'Not set';

  @override
  String get profileEditChange => 'Change';

  @override
  String get profileEditVerifiedDetails => 'Verified details';

  @override
  String get profileEditNameLabel => 'Full name';

  @override
  String get profileEditDobLabel => 'Date of birth';

  @override
  String get profileEditGenderLabel => 'Gender';

  @override
  String get profileEditAddressLabel => 'Address';

  @override
  String get profileEditBloodGroupLabel => 'Blood group';

  @override
  String get profileEditDeferredVerification =>
      'Changing this needs document verification — coming in a later update.';

  @override
  String get profileEditIdentityDocument => 'Identity document';

  @override
  String get profileEditCnicLabel => 'CNIC';

  @override
  String get profileEditCnicNote =>
      'Your CNIC can\'t be changed here. If it\'s wrong, contact support to request a correction.';

  @override
  String get profileEditChangeEmailTitle => 'Change your email';

  @override
  String get profileEditChangePhoneTitle => 'Change your phone';

  @override
  String profileEditChangeCurrent(String value) {
    return 'Current: $value';
  }

  @override
  String get profileEditNewEmailLabel => 'New email';

  @override
  String get profileEditNewPhoneLabel => 'New phone';

  @override
  String get profileEditEmailRequired => 'Enter your new email address.';

  @override
  String get profileEditEmailInvalid =>
      'That doesn\'t look like a valid email address.';

  @override
  String get profileEditPhoneInvalid =>
      'Enter a valid Pakistani mobile number (03XX-XXXXXXX).';

  @override
  String get profileEditSendCode => 'Send code';

  @override
  String profileEditEnterCode(String target) {
    return 'Enter the 6-digit code we sent to $target.';
  }

  @override
  String get profileEditCodeFieldLabel => 'Verification code';

  @override
  String get profileEditVerify => 'Verify';

  @override
  String profileEditOtpMismatch(String target) {
    return 'That code didn\'t match. Check the code we sent to $target and try again.';
  }

  @override
  String get profileEditChangeSendError =>
      'Couldn\'t send the code. Check your connection and try again.';

  @override
  String get profileEditEmailChanged => 'Email updated.';

  @override
  String get profileEditPhoneChanged => 'Phone updated.';

  @override
  String get profileEditPhoneComingSoon =>
      'Changing your phone by SMS isn\'t available yet — it\'s coming in a later update.';

  @override
  String get commonDone => 'Done';

  @override
  String get doctorStatToday => 'Today';

  @override
  String get doctorStatPending => 'Pending';

  @override
  String get doctorPrimaryCardTitle => 'Today\'s schedule';

  @override
  String get doctorPrimaryCardHelper =>
      'Encounters appear here once scheduling is live.';

  @override
  String get doctorActionFindPatient => 'Find patient';

  @override
  String get doctorActionEncounters => 'Encounters';

  @override
  String get nurseStatTasks => 'Tasks';

  @override
  String get nurseStatDue => 'Due';

  @override
  String get nursePrimaryCardTitle => 'Care tasks';

  @override
  String get nursePrimaryCardHelper =>
      'Assigned tasks appear here once wards are set up.';

  @override
  String get nurseActionVitals => 'Record vitals';

  @override
  String get nurseActionTasks => 'My tasks';

  @override
  String get labStatPending => 'Pending';

  @override
  String get labStatReady => 'Ready';

  @override
  String get labPrimaryCardTitle => 'Test orders';

  @override
  String get labPrimaryCardHelper =>
      'Incoming orders appear here once labs are connected.';

  @override
  String get labActionResults => 'Publish results';

  @override
  String get labActionOrders => 'Orders';

  @override
  String get labInboxLaneAvailable => 'Available';

  @override
  String get labInboxLaneInProgress => 'In progress';

  @override
  String get labInboxLaneOnHold => 'On hold';

  @override
  String labInboxNeedsAttention(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Needs attention · $count orders',
      one: 'Needs attention · 1 order',
      zero: 'Needs attention',
    );
    return '$_temp0';
  }

  @override
  String labInboxNewOrders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new orders',
      one: '1 new order',
    );
    return '$_temp0';
  }

  @override
  String get labInboxAccept => 'Accept';

  @override
  String get labInboxAcceptSuccess =>
      'Order accepted — details unlocked below.';

  @override
  String get labInboxAcceptLost => 'Another lab just accepted this order.';

  @override
  String get labInboxAcceptError =>
      'Couldn\'t accept this order. Check your connection and try again.';

  @override
  String get labInboxReconnecting => 'Reconnecting…';

  @override
  String get labInboxEmptyTitle => 'No incoming orders';

  @override
  String get labInboxEmptyBody =>
      'New lab orders appear here the moment a clinician places one.';

  @override
  String get labInboxErrorTitle => 'Couldn\'t refresh the queue';

  @override
  String get labInboxErrorBody =>
      'Showing the last-loaded orders. Check your connection and tap Retry.';

  @override
  String get labInboxRetry => 'Retry';

  @override
  String get labInboxLoadError =>
      'Couldn\'t refresh the queue. Showing the last-loaded orders.';

  @override
  String labInboxRowMeta(String appId, String time) {
    return '$appId · Placed $time';
  }

  @override
  String get labInboxNotificationsLabel => 'Notifications';

  @override
  String get labOrderDetailTitle => 'Order';

  @override
  String get labOrderOpenError =>
      'Couldn\'t open this order. Check your connection and tap Retry.';

  @override
  String get labOrderActionError =>
      'Couldn\'t complete that action. Check your connection and try again.';

  @override
  String get labOrderPreClaimHint => 'Details unlock after you accept.';

  @override
  String get labOrderAcceptCta => 'Accept order';

  @override
  String get labOrderAcceptedChip => 'Accepted by you';

  @override
  String get labOrderReasonLabel => 'Clinical reason';

  @override
  String get labOrderReasonEmpty => 'No clinical reason was provided.';

  @override
  String labOrderAgeYears(int age) {
    return '$age yrs';
  }

  @override
  String get labOrderMetaAppId => 'App-ID';

  @override
  String get labOrderMetaPlaced => 'Placed';

  @override
  String get labOrderEnterResults => 'Enter results';

  @override
  String get labOrderHoldCta => 'Put on hold';

  @override
  String get labOrderRejectCta => 'Reject…';

  @override
  String get labOrderRejectTitle => 'Reject this order?';

  @override
  String get labOrderRejectBody =>
      'Give a reason (e.g. hemolyzed sample, duplicate, wrong test). The ordering provider is notified and the order is closed.';

  @override
  String get labOrderRejectHint => 'Reason for rejecting';

  @override
  String get labOrderRejectMinHint => 'At least 10 characters.';

  @override
  String get labOrderRejectConfirm => 'Reject order';

  @override
  String get labOrderRejectCancel => 'Go back';

  @override
  String get labOrderRejectedToast =>
      'Order rejected — the ordering provider was notified.';

  @override
  String get labOrderHoldTitle => 'Put this order on hold?';

  @override
  String get labOrderHoldBody =>
      'Use this when you\'re waiting on a re-collection. It stays yours; the ordering provider is notified.';

  @override
  String get labOrderHoldConfirm => 'Put on hold';

  @override
  String get labOrderHoldCancel => 'Not yet';

  @override
  String get labOrderHeldToast =>
      'Order on hold — the ordering provider was notified.';

  @override
  String get labResultEntryTitle => 'Enter results';

  @override
  String get labResultDraftChip => 'Draft';

  @override
  String get labResultDraftSavedNote => 'Draft saved.';

  @override
  String labResultResultsSection(int count) {
    return 'Results · $count analytes · auto-flagged';
  }

  @override
  String labResultValueCount(int valued, int total) {
    return '$valued of $total values entered';
  }

  @override
  String get labResultValueHint => 'Value';

  @override
  String get labResultInvalidNumber => 'Enter a number.';

  @override
  String get labResultAddAnalyte => 'Add analyte';

  @override
  String get labResultAddAnalyteHint => 'Search LOINC analytes';

  @override
  String get labResultAddAnalyteError =>
      'Couldn\'t search analytes. Try again.';

  @override
  String get labResultRemoveAnalyte => 'Remove analyte';

  @override
  String get labResultTypeLabel => 'Value type';

  @override
  String get labResultTypeNumeric => 'Numeric';

  @override
  String get labResultTypeCoded => 'Coded';

  @override
  String get labResultTypeText => 'Text';

  @override
  String get labResultTypeBoolean => 'Yes / No';

  @override
  String get labResultTypeInteger => 'Integer';

  @override
  String get labResultBoolTrue => 'Positive';

  @override
  String get labResultBoolFalse => 'Negative';

  @override
  String get labResultCodedHint => 'Select a result';

  @override
  String get labResultCodedNone => 'No coded answers for this analyte.';

  @override
  String get labResultUnitLabel => 'Unit';

  @override
  String get labResultRangeLow => 'Low';

  @override
  String get labResultRangeHigh => 'High';

  @override
  String labResultRangeLabel(String range) {
    return 'Ref: $range';
  }

  @override
  String get labResultRangeHint =>
      'Range prefilled from the catalog — confirm or edit it.';

  @override
  String get labResultOverrideLabel => 'Interpretation';

  @override
  String get labResultOverrideAuto => 'Auto';

  @override
  String get labResultNoteLabel => 'Note';

  @override
  String get labResultNoteHint => 'Optional analyte note';

  @override
  String get labResultFlagNormal => 'Normal';

  @override
  String get labResultFlagLow => 'Low';

  @override
  String get labResultFlagHigh => 'High';

  @override
  String get labResultFlagAbnormal => 'Abnormal';

  @override
  String get labResultFlagCritical => 'Critical';

  @override
  String get labResultFlagPending => 'Pending';

  @override
  String get labResultSpecimenSection => 'Specimen';

  @override
  String get labResultSpecimenType => 'Specimen type';

  @override
  String get labResultSpecimenTypeHint => 'e.g. blood, urine, serum';

  @override
  String get labResultSpecimenNote => 'Specimen note (optional)';

  @override
  String get labResultSpecimenNoteHint => 'e.g. hemolyzed; non-fasting';

  @override
  String get labResultPickDate => 'Set date & time';

  @override
  String get labResultNotCollected => 'Collection time not set';

  @override
  String get labResultAttachSection => 'Attach report (PDF or image)';

  @override
  String get labResultAttachPdf => 'Add PDF';

  @override
  String get labResultAttachImage => 'Add image';

  @override
  String get labResultAttachEmpty => 'No files attached yet.';

  @override
  String get labResultRemoveFile => 'Remove file';

  @override
  String get labResultAttachTooLarge => 'That file is over the 10 MB limit.';

  @override
  String get labResultAttachBadType =>
      'Only PDF or image files can be attached.';

  @override
  String get labResultAttachError => 'Couldn\'t attach the file. Try again.';

  @override
  String get labResultRemoveTitle => 'Remove this file?';

  @override
  String labResultRemoveBody(String file) {
    return '$file will be marked entered-in-error and hidden from the report — the record keeps an audit trail; this can\'t be undone.';
  }

  @override
  String get labResultRemoveConfirm => 'Remove file';

  @override
  String get labResultRemoveCancel => 'Keep file';

  @override
  String get labResultRemovedToast => 'File removed.';

  @override
  String get labResultPublishCta => 'Publish results';

  @override
  String get labResultSaveClose => 'Save draft & close';

  @override
  String get labResultPublishGateBlocked =>
      'Add at least one value or a report file to publish.';

  @override
  String get labResultPublishTitle => 'Publish these results?';

  @override
  String labResultPublishBody(String test) {
    return 'This posts $test to the patient\'s record and notifies them and the ordering provider. Confirm it\'s complete — you can still publish a correction later.';
  }

  @override
  String get labResultReauthLabel => 'Confirm your password';

  @override
  String get labResultReauthHint => 'Account password';

  @override
  String get labResultPublishConfirm => 'Publish';

  @override
  String get labResultPublishCancel => 'Keep editing';

  @override
  String get labResultPublishedToast =>
      'Results published — the patient and ordering provider were notified.';

  @override
  String get labResultPublishedCritical =>
      'Critical result published — the patient and ordering provider were notified.';

  @override
  String get labResultReauthFailed =>
      'That password didn\'t match. The results were not published.';

  @override
  String get labResultPublishError =>
      'Couldn\'t publish — your draft is kept. Try again.';

  @override
  String get labResultSaveError =>
      'Couldn\'t save that change — it\'s kept locally. Try again.';

  @override
  String get labResultLoadError =>
      'Couldn\'t open this result draft. Try again.';

  @override
  String get labResultOfflineError =>
      'You\'re offline — keep entering; publishing needs a connection.';

  @override
  String get debugScreenLabOrderClaimable =>
      'Lab order — claimable (pre-claim)';

  @override
  String get debugScreenLabOrderAccepted => 'Lab order — accepted (revealed)';

  @override
  String get debugScreenLabResultEntry => 'Lab result entry (grid)';

  @override
  String get debugScreenLabResults => 'Lab · Results tab (my work)';

  @override
  String get labResultsTitle => 'My results';

  @override
  String get labResultsSearchHint => 'Search by App-ID, test or date';

  @override
  String get labResultsFilterAll => 'All';

  @override
  String get labReportStatusDraft => 'Draft';

  @override
  String get labReportStatusPreliminary => 'Preliminary';

  @override
  String get labReportStatusFinal => 'Final';

  @override
  String get labResultUnmappedOrder =>
      'No measurements are configured for this order. Check the laboratory catalog.';

  @override
  String get labResultIncompletePanel =>
      'Complete all required measurements in the configured units before releasing this report.';

  @override
  String get labPublishedAmended => 'Amended';

  @override
  String get labPublishedCorrected => 'Corrected';

  @override
  String get labPublishedAppended => 'Appended';

  @override
  String get labPublishedCollected => 'Collected';

  @override
  String get labPublishedIssued => 'Issued';

  @override
  String get labPublishedConclusion => 'Laboratory conclusion';

  @override
  String get labPublishedMissingPayload =>
      'This report was released without a readable result or attachment. Contact the laboratory to verify it.';

  @override
  String get labPublishedAttachment => 'Report attachment';

  @override
  String get labPublishedValueUnavailable => 'Value unavailable';

  @override
  String get labResultsResume => 'Resume';

  @override
  String get labResultsEmptyTitle => 'No results yet';

  @override
  String get labResultsEmptyBody =>
      'Orders you accept and start will show here as drafts.';

  @override
  String get labResultsFinalEmptyTitle => 'No published results yet';

  @override
  String get labResultsFinalEmptyBody =>
      'Results you publish will appear here.';

  @override
  String get labResultsSearchEmptyTitle => 'No matches';

  @override
  String get labResultsSearchEmptyBody => 'No results match your search.';

  @override
  String get labResultsError =>
      'Couldn\'t load your results. Check your connection and tap Retry.';

  @override
  String get labResultsRetry => 'Retry';

  @override
  String labResultsAppIdShort(String appId) {
    return 'ID $appId';
  }

  @override
  String get commonClear => 'Clear';

  @override
  String labInboxNotificationsUnread(String label, int count) {
    return '$label, $count unread';
  }

  @override
  String get debugLabSection => 'Lab (Phase 5)';

  @override
  String get debugScreenLabInbox => 'Lab inbox (realtime)';

  @override
  String get debugScreenLabRealtimeSpike => 'Lab realtime spike (Task 1)';

  @override
  String get pharmacistStatQueue => 'Queue';

  @override
  String get pharmacistStatFilled => 'Filled';

  @override
  String get pharmacistPrimaryCardTitle => 'Prescription queue';

  @override
  String get pharmacistPrimaryCardHelper =>
      'Prescriptions to fill appear here once pharmacies are connected.';

  @override
  String get pharmacistActionFill => 'Fill prescription';

  @override
  String get pharmacistActionInventory => 'Inventory';

  @override
  String get pharmacyInboxLaneNew => 'New';

  @override
  String get pharmacyInboxLaneInProgress => 'In progress';

  @override
  String get pharmacyInboxLaneOnHold => 'On hold';

  @override
  String pharmacyInboxNeedsAttention(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Needs attention · $count urgent',
      one: 'Needs attention · 1 urgent',
      zero: 'Needs attention',
    );
    return '$_temp0';
  }

  @override
  String pharmacyInboxNewPrescriptions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new prescriptions',
      one: '1 new prescription',
    );
    return '$_temp0';
  }

  @override
  String get pharmacyInboxAccept => 'Accept';

  @override
  String get pharmacyInboxAcceptSuccess =>
      'Prescription accepted — details unlocked below.';

  @override
  String get pharmacyInboxAcceptLost =>
      'Another pharmacy just accepted this prescription.';

  @override
  String get pharmacyInboxAcceptError =>
      'Couldn\'t accept this prescription. Check your connection and try again.';

  @override
  String get pharmacyInboxReconnecting => 'Reconnecting…';

  @override
  String get pharmacyInboxEmptyTitle => 'No incoming prescriptions';

  @override
  String get pharmacyInboxEmptyBody =>
      'New prescriptions appear here the moment a prescriber sends one.';

  @override
  String get pharmacyInboxErrorTitle => 'Couldn\'t refresh the queue';

  @override
  String get pharmacyInboxErrorBody =>
      'Showing the last-loaded prescriptions. Check your connection and tap Retry.';

  @override
  String get pharmacyInboxRetry => 'Retry';

  @override
  String pharmacyInboxRowMeta(String category, String time) {
    return '$category · $time';
  }

  @override
  String get pharmacyInboxNotificationsLabel => 'Notifications — coming soon';

  @override
  String get pharmacyInboxInventory => 'Inventory';

  @override
  String get pharmacyInboxComingLater => 'Coming later';

  @override
  String get debugPharmacySection => 'Pharmacy (Phase 6)';

  @override
  String get debugScreenPharmacyInbox => 'Pharmacy inbox (realtime)';

  @override
  String get debugScreenPharmacyRealtimeSpike =>
      'Pharmacy realtime spike (Task 1)';

  @override
  String get pharmacyRxDetailTitle => 'Prescription';

  @override
  String get pharmacyRxOpenError =>
      'Couldn\'t open this prescription. Check your connection and tap Retry.';

  @override
  String get pharmacyRxActionError =>
      'Couldn\'t complete that action. Check your connection and try again.';

  @override
  String get pharmacyRxPreClaimHint => 'Details unlock after you accept.';

  @override
  String get pharmacyRxAcceptCta => 'Accept prescription';

  @override
  String get pharmacyRxAcceptedChip => 'Accepted by you';

  @override
  String get pharmacyRxDosageLabel => 'Dosage';

  @override
  String get pharmacyRxInstructionsLabel => 'Instructions';

  @override
  String get pharmacyRxInstructionsEmpty => 'No instructions were provided.';

  @override
  String pharmacyRxAgeYears(int age) {
    return '$age yrs';
  }

  @override
  String get pharmacyRxMetaAppId => 'App-ID';

  @override
  String get pharmacyRxMetaPlaced => 'Placed';

  @override
  String get pharmacyRxMetaRefills => 'Refills';

  @override
  String pharmacyRxRefillsValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count refills',
      one: '1 refill',
      zero: 'No refills',
    );
    return '$_temp0';
  }

  @override
  String pharmacyRxDurationDays(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get pharmacyRxDispenseCta => 'Dispense…';

  @override
  String get pharmacyRxHoldCta => 'Put on hold';

  @override
  String get pharmacyRxDeclineCta => 'Decline…';

  @override
  String get pharmacyRxDeclineTitle => 'Decline this prescription?';

  @override
  String get pharmacyRxDeclineBody =>
      'Give a reason (e.g. out of stock, needs clarification, wrong item). The prescriber is notified and the prescription is returned.';

  @override
  String get pharmacyRxDeclineHint => 'Reason for declining';

  @override
  String get pharmacyRxDeclineMinHint => 'At least 10 characters.';

  @override
  String get pharmacyRxDeclineConfirm => 'Decline prescription';

  @override
  String get pharmacyRxDeclineCancel => 'Go back';

  @override
  String get pharmacyRxDeclinedToast =>
      'Prescription declined — the prescriber was notified.';

  @override
  String get pharmacyRxHoldTitle => 'Put this prescription on hold?';

  @override
  String get pharmacyRxHoldBody =>
      'Use this while you wait on stock or the patient. It stays yours; the prescriber is notified.';

  @override
  String get pharmacyRxHoldConfirm => 'Put on hold';

  @override
  String get pharmacyRxHoldCancel => 'Not yet';

  @override
  String get pharmacyRxHeldToast =>
      'Prescription on hold — the prescriber was notified.';

  @override
  String get pharmacyDispenseTitle => 'Dispense';

  @override
  String get debugScreenPharmacyRxClaimable =>
      'Prescription — claimable (pre-claim)';

  @override
  String get debugScreenPharmacyRxAccepted =>
      'Prescription — accepted (revealed)';

  @override
  String get debugScreenPharmacyDispense =>
      'Dispense — RX-02 safety panel (tier mix)';

  @override
  String get safetyPanelHeader => 'Safety checks';

  @override
  String get safetyPanelRunning => 'Running safety checks…';

  @override
  String get safetyAllClearTitle => 'No interactions found';

  @override
  String get safetyAllClearSubline =>
      'Checked allergies, active medicines, and duplicate therapy.';

  @override
  String get safetyHonestyNote =>
      'Checks cover your Wumi Health prescriptions — not medicines obtained elsewhere.';

  @override
  String get safetyCoverageWarning =>
      'Some records you have hidden may not be included in these checks.';

  @override
  String get safetyFailClosedTitle => 'Couldn\'t run the safety checks';

  @override
  String get safetyFailClosedBody =>
      'Dispensing is paused until they finish — tap Retry.';

  @override
  String get safetyRecordAccessDeniedBody =>
      'This patient\'s records couldn\'t be read for the safety check, so dispensing is paused.';

  @override
  String get safetyAdvisoryFailClosedBody =>
      'Couldn\'t run the interaction checks. You can still prescribe — the allergy check applies — or tap Retry.';

  @override
  String get safetyRetry => 'Retry';

  @override
  String get safetyTierContraindicated => 'Contraindicated';

  @override
  String get safetyTierContraindicatedHoist =>
      'Contraindicated — do not dispense';

  @override
  String get safetyTierMajor => 'Major';

  @override
  String get safetyTierModerate => 'Moderate';

  @override
  String get safetyKindUnresolved => 'Couldn\'t verify this product';

  @override
  String safetyPair(String a, String b) {
    return '$a + $b';
  }

  @override
  String safetySourceLabel(String source) {
    return 'Source: $source';
  }

  @override
  String get safetyActionRecordReason => 'Record a reason';

  @override
  String get safetyReasonRecorded => 'Reason recorded';

  @override
  String get safetyChangeReason => 'Change';

  @override
  String get safetyGateContraindicated =>
      'Dispensing is blocked by a contraindication. Decline the prescription, or ask the prescriber to change it.';

  @override
  String get safetyGateNeedsReason =>
      'Record a reason on each flagged interaction to dispense.';

  @override
  String get safetyGateFailClosed =>
      'Dispensing is paused until the safety checks finish.';

  @override
  String get safetyReasonSheetTitle => 'Record a reason';

  @override
  String get safetyReasonSheetIntro =>
      'Choose the reason you\'re dispensing despite this interaction. This is recorded on the dispense.';

  @override
  String get safetyReasonNoteLabel => 'Add a note (optional)';

  @override
  String get safetyReasonNoteHint => 'Any extra context for the record';

  @override
  String get safetyReasonConfirm => 'Save reason';

  @override
  String get safetyReasonCancel => 'Cancel';

  @override
  String get safetyReasonPrescriberReviewed =>
      'The prescriber has reviewed and approved this';

  @override
  String get safetyReasonActedOnGuidance => 'I\'ve acted on the guidance above';

  @override
  String get safetyReasonBenefitOutweighs =>
      'The benefit outweighs the risk for this patient';

  @override
  String get safetyReasonPatientCounselled =>
      'Patient counselled; monitoring arranged';

  @override
  String get safetyReasonProductConfirmedPack =>
      'Confirmed the active ingredient from the pack';

  @override
  String get safetyReasonProductConfirmedPrescriber =>
      'Confirmed the product with the prescriber';

  @override
  String get pharmacyDispenseAcceptedChip => 'Accepted';

  @override
  String get pharmacyDispenseDraftSaved => 'Draft saved';

  @override
  String pharmacyDispenseAgeSex(int age, String sex) {
    return '$age yrs · $sex';
  }

  @override
  String get pharmacyDispenseInstructionsEmpty => 'No extra instructions.';

  @override
  String get pharmacyDispenseFormSection => 'Dispense';

  @override
  String get pharmacyDispenseQuantityLabel => 'Quantity dispensed';

  @override
  String get pharmacyDispenseQuantityHint => 'e.g. 30';

  @override
  String get pharmacyDispenseUnitLabel => 'Unit';

  @override
  String get pharmacyDispenseUnitHint => 'e.g. tablet';

  @override
  String get pharmacyDispenseQuantityRequired =>
      'Enter a quantity to dispense.';

  @override
  String get pharmacyDispenseQuantityInvalid => 'Enter a valid number.';

  @override
  String get pharmacyDispenseUnitRequired => 'Enter the unit (e.g. tablet).';

  @override
  String pharmacyDispenseRefillContext(int fill, int total) {
    return 'Fill $fill of $total';
  }

  @override
  String pharmacyDispenseDispensedCount(int count) {
    return 'Dispensed $count×';
  }

  @override
  String get pharmacyDispenseNoRefills =>
      'No refills left on this prescription.';

  @override
  String get pharmacyDispenseSubstitutionSection => 'Substitution';

  @override
  String get pharmacyDispenseSubstitutionLabel =>
      'Dispensed product (if substituted)';

  @override
  String get pharmacyDispenseSubstitutionHelper =>
      'Dispensing something other than the prescribed generic? Record the exact product (e.g. Augmentin 625mg).';

  @override
  String get pharmacyDispenseCta => 'Dispense medication';

  @override
  String get pharmacyDispenseSaveClose => 'Save & close';

  @override
  String get pharmacyDispenseReauthTitle => 'Dispense this medication?';

  @override
  String pharmacyDispenseReauthBody(String drug) {
    return 'This records a dispense of $drug to the patient\'s record and notifies them and the prescriber. Confirm your password to continue.';
  }

  @override
  String get pharmacyDispenseReauthLabel => 'Confirm your password';

  @override
  String get pharmacyDispenseReauthHint => 'Your account password';

  @override
  String get pharmacyDispenseReauthConfirm => 'Dispense';

  @override
  String get pharmacyDispenseReauthCancel => 'Keep reviewing';

  @override
  String get pharmacyDispensedFullToast =>
      'Dispensed — the patient and prescriber have been notified. Marked fulfilled.';

  @override
  String get pharmacyDispensedPartialToast =>
      'Partial fill recorded — the prescription stays open for the balance.';

  @override
  String get pharmacyDispenseErrorReauth =>
      'That password wasn\'t right. Dispensing needs you to confirm your password.';

  @override
  String get pharmacyDispenseErrorContraindicated =>
      'Dispensing is blocked by a contraindication.';

  @override
  String get pharmacyDispenseErrorUnacked =>
      'Record a reason on each flagged interaction before dispensing.';

  @override
  String get pharmacyDispenseErrorFindingsChanged =>
      'The safety checks changed — please review them again.';

  @override
  String get pharmacyDispenseErrorSafetyFailed =>
      'Couldn\'t run the safety checks. Dispensing is paused — tap Retry.';

  @override
  String get pharmacyDispenseErrorNoRefills =>
      'No refills left on this prescription.';

  @override
  String get pharmacyDispenseErrorOverDispense =>
      'That\'s more than the prescription allows.';

  @override
  String get pharmacyDispenseErrorNotDispensable =>
      'This prescription can no longer be dispensed.';

  @override
  String get pharmacyDispenseErrorExpired => 'This prescription has expired.';

  @override
  String get pharmacyDispenseErrorUnit =>
      'The unit doesn\'t match this prescription\'s dispensing unit.';

  @override
  String get pharmacyDispenseErrorNotAuthorized =>
      'You can\'t dispense this prescription.';

  @override
  String get pharmacyDispenseErrorOffline =>
      'You\'re offline — dispensing needs a connection. Your entries are saved.';

  @override
  String get pharmacyDispenseErrorGeneric =>
      'Couldn\'t record this dispense right now. Your entries and safety acknowledgements are saved — check your connection and try again.';

  @override
  String get pharmacyDispenseLoadError =>
      'Couldn\'t open this dispense. Check your connection and tap Retry.';

  @override
  String get pharmacyDispenseFillsSection => 'Dispense history';

  @override
  String get pharmacyDispenseFillDispensedChip => 'Dispensed';

  @override
  String get pharmacyDispenseFillCorrectedChip => 'Corrected';

  @override
  String get pharmacyDispenseFillCorrectCta => 'Correct a dispense';

  @override
  String get pharmacyCorrectDispenseTitle => 'Correct this dispense?';

  @override
  String get pharmacyCorrectDispenseBody =>
      'This marks the dispense entered-in-error and reopens the prescription — the record keeps an audit trail; this can\'t be undone.';

  @override
  String get pharmacyCorrectDispenseConfirm => 'Correct dispense';

  @override
  String get pharmacyCorrectDispenseCancel => 'Keep it';

  @override
  String get pharmacyCorrectDispenseToast =>
      'Dispense corrected — marked entered-in-error.';

  @override
  String get debugScreenPharmacyPrescriptions =>
      'Pharmacy · Prescriptions tab (my work)';

  @override
  String get pharmacyRxTabTitle => 'My prescriptions';

  @override
  String get pharmacyRxSearchHint => 'Search by App-ID, drug or date';

  @override
  String get pharmacyRxFilterPending => 'Pending';

  @override
  String get pharmacyRxFilterPartial => 'Partially filled';

  @override
  String get pharmacyRxFilterDispensed => 'Dispensed';

  @override
  String get pharmacyRxFilterDeclined => 'Declined';

  @override
  String get pharmacyRxStatusPending => 'Pending';

  @override
  String get pharmacyRxStatusOnHold => 'On hold';

  @override
  String get pharmacyRxStatusPartial => 'Partially filled';

  @override
  String get pharmacyRxStatusDispensed => 'Dispensed';

  @override
  String get pharmacyRxStatusDeclined => 'Declined';

  @override
  String get pharmacyRxResume => 'Resume';

  @override
  String pharmacyRxAppIdShort(String appId) {
    return 'ID $appId';
  }

  @override
  String pharmacyRxPartialFill(String dispensed, String total) {
    return '$dispensed of $total';
  }

  @override
  String get pharmacyRxEmptyTitle => 'No prescriptions yet';

  @override
  String get pharmacyRxEmptyBody =>
      'Scripts you accept and start dispensing show here.';

  @override
  String get pharmacyRxDispensedEmptyTitle => 'No dispensed prescriptions yet';

  @override
  String get pharmacyRxDispensedEmptyBody =>
      'Prescriptions you dispense will appear here.';

  @override
  String get pharmacyRxSearchEmptyTitle => 'No matches';

  @override
  String get pharmacyRxSearchEmptyBody => 'No prescriptions match your search.';

  @override
  String get pharmacyRxError =>
      'Couldn\'t load your prescriptions. Check your connection and tap Retry.';

  @override
  String get pharmacyRxRetry => 'Retry';

  @override
  String get adminStatStaff => 'Staff';

  @override
  String get adminStatPending => 'Pending';

  @override
  String get adminPrimaryCardTitle => 'Facility overview';

  @override
  String get adminPrimaryCardHelper =>
      'Staff and facility activity appear here as your facility grows.';

  @override
  String get adminActionUsers => 'Manage users';

  @override
  String get adminActionSettings => 'Settings';

  @override
  String get superAdminStatUsers => 'Users';

  @override
  String get superAdminStatFacilities => 'Facilities';

  @override
  String get superAdminPrimaryCardTitle => 'Platform overview';

  @override
  String get superAdminPrimaryCardHelper =>
      'Platform-wide activity appears here as the network grows.';

  @override
  String get superAdminActionUsers => 'All users';

  @override
  String get superAdminActionAudit => 'Audit log';

  @override
  String get shellPlaceholderTitle => 'Coming soon';

  @override
  String get shellPlaceholderBody => 'This area arrives in a later update.';

  @override
  String get debugScreenPatientHome => 'Patient Home';

  @override
  String get debugScreenDoctorHome => 'Doctor Home';

  @override
  String get debugScreenNurseHome => 'Nurse Home';

  @override
  String get debugScreenLabHome => 'Lab Home';

  @override
  String get debugScreenPharmacistHome => 'Pharmacist Home';

  @override
  String get debugScreenAdminHome => 'Admin Home';

  @override
  String get debugScreenSuperAdminHome => 'Super Admin Home';

  @override
  String get debugScreenHealthCard => 'Health Card (Placeholder)';

  @override
  String get debugScreenPatientRecords => 'Patient · Records (Placeholder)';

  @override
  String get debugScreenPatientProfile => 'Patient · Profile hub';

  @override
  String get debugScreenProfileEdit => 'Patient · Profile edit';

  @override
  String get debugRoleShellsSection => 'Role shells';

  @override
  String get mfaSetupTitle => 'Set up two-factor authentication';

  @override
  String mfaSetupStepLabel(int current, int total) {
    return 'Step $current of $total';
  }

  @override
  String get mfaSetupScanBody =>
      'Scan with an authenticator app on another device — or, if it\'s on this phone, open it directly or paste the key.';

  @override
  String get mfaSetupStaffNote =>
      'Two-factor authentication is required for your role.';

  @override
  String get mfaSetupOpenInApp => 'Open in authenticator app';

  @override
  String get mfaSetupNoAuthenticatorApp =>
      'No authenticator app found — copy the setup key below.';

  @override
  String get mfaSetupSecretLabel => 'Can\'t scan? Enter this setup key';

  @override
  String get mfaSetupCopyKey => 'Copy setup key';

  @override
  String get mfaSetupKeyCopied => 'Setup key copied';

  @override
  String get mfaSetupContinue => 'Continue';

  @override
  String get mfaSetupEnterCodeLabel => 'Enter the 6-digit code from your app';

  @override
  String get mfaSetupVerifyCta => 'Turn on 2FA';

  @override
  String get mfaSetupBack => 'Back';

  @override
  String get mfaSetupVerifyError =>
      'That code didn\'t match. Open your authenticator app and enter the current 6-digit code.';

  @override
  String get mfaSetupEnrollError =>
      'Couldn\'t start two-factor setup. Please try again.';

  @override
  String get mfaSetupSuccessTitle => 'You\'re protected';

  @override
  String get mfaSetupSuccessBody => 'Two-factor authentication is on.';

  @override
  String get mfaSetupDone => 'Done';

  @override
  String get mfaChallengeTitle => 'Two-factor verification';

  @override
  String get mfaChallengeBody =>
      'Enter the 6-digit code from your authenticator app.';

  @override
  String get mfaChallengeError =>
      'Incorrect code. Try the current code from your authenticator app.';

  @override
  String get mfaChallengeRecoveryLink => 'Use a recovery code';

  @override
  String get mfaChallengeRecoverySoon =>
      'Recovery codes coming in a later phase.';

  @override
  String get mfaChallengeNoFactor =>
      'No authenticator is set up for this account.';

  @override
  String get phoneAddTitle => 'Add your phone number';

  @override
  String get phoneAddHelper => 'We\'ll send a 6-digit code to confirm it.';

  @override
  String get phoneAddFieldLabel => 'Phone number';

  @override
  String get phoneAddSendCta => 'Send code';

  @override
  String get phoneAddVerifyCta => 'Verify number';

  @override
  String get phoneAddInvalidNumber =>
      'Enter a valid Pakistani mobile number (03XX-XXXXXXX).';

  @override
  String get phoneAddComingSoon =>
      'SMS verification is coming soon. Use an authenticator app for two-step verification.';

  @override
  String get phoneAddDevModeNotice =>
      'Dev mode: using Supabase test OTP (config.toml [auth.sms.test_otp]).';

  @override
  String get phoneAddVerifiedNotice => 'Phone number verified.';

  @override
  String get phoneAddSendError => 'Couldn\'t send the code. Please try again.';

  @override
  String get phoneAddVerifyError =>
      'That code is incorrect or has expired. Check your messages or resend a new code.';

  @override
  String get debugScreenMfaSetup => 'MFA Setup (TOTP)';

  @override
  String get debugScreenMfaChallenge => 'MFA Challenge';

  @override
  String get debugScreenPhoneAdd => 'Phone Add + Verify';

  @override
  String get biometricLockTitle => 'Welcome back';

  @override
  String get biometricLockSubtitle => 'Unlock to continue to your account.';

  @override
  String get biometricUnlock => 'Unlock';

  @override
  String get signInWithPasswordInstead => 'Use password instead';

  @override
  String biometricAttemptCounter(int count) {
    return 'Attempt $count of 3';
  }

  @override
  String get vaultLockTitle => 'Your Vault';

  @override
  String get vaultLockBody =>
      'This area keeps your most sensitive records locked. Unlock to continue.';

  @override
  String get vaultUnlockBiometrics => 'Unlock with biometrics';

  @override
  String get vaultUseCode => 'Use a 6-digit code';

  @override
  String get vaultComingSoon => 'Vault is coming in a later phase.';

  @override
  String get vaultComingSoonDetail =>
      'Secure document storage and your sensitive-records vault will be available once your health record is established.';

  @override
  String get vaultReadyNote =>
      'Your Vault is ready. You\'ll be able to add tests, visits, and reports here.';

  @override
  String get learnMore => 'Learn more';

  @override
  String get debugScreenBiometricLock => 'Biometric Lock Screen';

  @override
  String get debugScreenVault => 'Vault (placeholder)';

  @override
  String get commonGenericError => 'Something went wrong. Please try again.';

  @override
  String get statusOn => 'On';

  @override
  String get statusComingSoon => 'Coming soon';

  @override
  String get statusNotConfigured => 'Not configured';

  @override
  String get statusNotConnected => 'Not connected';

  @override
  String get securityTitle => 'Security';

  @override
  String get security2faSection => 'Two-factor authentication';

  @override
  String get security2faAuthApp => 'Authenticator app';

  @override
  String get security2faActive =>
      'Active — your account is protected with a code';

  @override
  String get security2faNotSetUp =>
      'Not set up — tap to add an authenticator app';

  @override
  String get security2faSms => 'SMS verification';

  @override
  String get securityPhoneSection => 'Phone number';

  @override
  String get securityPhoneAdd => 'Add a phone number';

  @override
  String get securityPhoneComingSoon => 'Phone verification is coming soon';

  @override
  String get securityBiometricSection => 'Biometric unlock';

  @override
  String get securityBiometricTitle => 'Unlock with biometrics';

  @override
  String get securityBiometricSubtitle =>
      'Unlock the app with your fingerprint or face.';

  @override
  String get securityBiometricUnavailable => 'No biometric hardware detected';

  @override
  String get securitySessionSection => 'Session security';

  @override
  String get securitySessionLockTitle => 'Lock when I close the app';

  @override
  String get securitySessionLockSubtitle =>
      'Require unlock each time you reopen Wumi Health.';

  @override
  String get securityIdleTimeoutLabel => 'Lock after inactivity';

  @override
  String get securityTimeout5 => '5 min';

  @override
  String get securityTimeout15 => '15 min';

  @override
  String get securityTimeout30 => '30 min';

  @override
  String get securityTimeout60 => '60 min';

  @override
  String get securityTimeoutNever => 'Never';

  @override
  String get securityVaultSection => 'Vault unlock method';

  @override
  String get securityVaultHelper =>
      'Your Vault is always locked. Choose how you unlock it.';

  @override
  String get securityVaultMethodBiometric => 'Biometrics';

  @override
  String get securityVaultMethodCode => '6-digit code';

  @override
  String get securityDeveloperSection => 'Developer';

  @override
  String get securityDeveloperMenu => 'Debug menu';

  @override
  String get emailDeliveryTitle => 'Email delivery';

  @override
  String get emailDeliveryProviderLabel => 'Provider';

  @override
  String get emailDeliveryProviderValue => 'Supabase (default)';

  @override
  String get emailDeliveryCustomSmtpLabel => 'Custom SMTP';

  @override
  String get emailDeliveryCustomSmtpValue => 'Send email from your own domain';

  @override
  String get emailDeliveryInfoBanner =>
      'Configure custom SMTP in your Supabase project\'s Auth settings to send emails from your own domain.';

  @override
  String get smsGatewayTitle => 'SMS gateway';

  @override
  String get smsGatewayStatusLabel => 'Gateway status';

  @override
  String get smsGatewayConfigHelp =>
      'To enable SMS verification, configure Twilio, Vonage, or another SMS provider in your Supabase project\'s Auth settings.';

  @override
  String get splashValueLine => 'One health record, owned by you.';

  @override
  String get splashGetStarted => 'Get started';

  @override
  String get splashHaveAccount => 'I already have an account';

  @override
  String get debugScreenSecuritySettings => 'Security Settings';

  @override
  String get debugScreenEmailDelivery => 'Email Delivery (DF-08)';

  @override
  String get debugScreenSmsGateway => 'SMS Gateway (DF-13)';

  @override
  String get debugScreenSplash => 'Splash / Onboarding';

  @override
  String get debugScreenOutboxDeadLetter => 'Outbox Dead-letter (A5)';

  @override
  String get outboxDeadLetterTitle => 'Some changes couldn\'t be saved';

  @override
  String get outboxDeadLetterBody =>
      'We tried a few times and couldn\'t sync these. Retry, or discard them.';

  @override
  String get outboxOfflineBanner =>
      'You\'re offline — your changes are saved and will sync.';

  @override
  String outboxPendingChangesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count changes waiting to sync',
      one: '1 change waiting to sync',
    );
    return '$_temp0';
  }

  @override
  String get outboxAllSynced => 'All changes synced.';

  @override
  String get outboxRetry => 'Retry';

  @override
  String get outboxDiscard => 'Discard';

  @override
  String get outboxDiscardConfirmTitle => 'Discard this change?';

  @override
  String get outboxDiscardConfirmBody =>
      'Discard this change? It won\'t be saved.';

  @override
  String get outboxDeadLetterEmpty => 'Nothing here right now';

  @override
  String get outboxDeadLetterEmptyBody =>
      'Changes that fail to sync after several retries will show up here so you can retry or discard them.';

  @override
  String outboxDeadLetterAttempts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tried $count times',
      one: 'Tried 1 time',
    );
    return '$_temp0';
  }

  @override
  String get identityCaptureTitle => 'Complete your health profile';

  @override
  String get identityIdTypeLabel => 'ID type';

  @override
  String get identityIdTypeHint => 'Choose the ID you have';

  @override
  String get identityIdTypeCnic => 'CNIC';

  @override
  String get identityIdTypeBform => 'B-Form';

  @override
  String get identityIdTypePassport => 'Passport';

  @override
  String get identityIdTypeNone => 'None yet';

  @override
  String get identityCnicLabel => 'CNIC';

  @override
  String get identityCnicHelper => '13 digits — shown as XXXXX-XXXXXXX-X.';

  @override
  String get identityCnicError => 'CNIC must be 13 digits.';

  @override
  String get identityBformLabel => 'B-Form number';

  @override
  String get identityPassportLabel => 'Passport number';

  @override
  String get identityNoneYetNote => 'No ID yet? You can add one later.';

  @override
  String get identityGivenNameLabel => 'Given name';

  @override
  String get identityFamilyNameLabel => 'Family name';

  @override
  String get identityNameRequiredError => 'This field is required.';

  @override
  String get identityDobLabel => 'Date of birth';

  @override
  String get identityDobRequired => 'Date of birth is required.';

  @override
  String get identityGenderLabel => 'Gender';

  @override
  String get identityGenderRequired => 'Gender is required.';

  @override
  String get identityGenderMale => 'Male';

  @override
  String get identityGenderFemale => 'Female';

  @override
  String get identityGenderOther => 'Other';

  @override
  String get identityPhoneLabel => 'Phone';

  @override
  String get identityPhoneHelper => '03XX-XXXXXXX';

  @override
  String get identityPhoneError => 'Enter a valid Pakistani mobile number.';

  @override
  String get identityEkycChipLabel => 'Verification pending';

  @override
  String get identityEkycExplainer =>
      'We\'ll verify your CNIC with NADRA once that\'s available — you can continue now.';

  @override
  String get identitySaveCta => 'Save identity';

  @override
  String get identitySaveSuccess => 'Identity saved.';

  @override
  String get identitySaveError =>
      'Something went wrong saving your identity. Please try again.';

  @override
  String get identityCnicMatchesExisting =>
      'That CNIC is already on file. If this is you, you can claim that record.';

  @override
  String get identityClaimThatRecord => 'Claim that record';

  @override
  String get identityOfflineQueued =>
      'You\'re offline — your details are saved and will sync.';

  @override
  String get completeProfilePromptTitle => 'Finish setting up your record';

  @override
  String get completeProfilePromptBody =>
      'Add your ID and details so your health card and record are ready.';

  @override
  String get completeProfilePromptDismiss => 'Not now';

  @override
  String get debugScreenIdentityCapture => 'Identity Capture (A1)';

  @override
  String get debugScreenConsentList => 'Consent List (A3)';

  @override
  String get debugScreenForcedChangePassword => 'Forced Change Password (A4a)';

  @override
  String get debugScreenClaimRedeem => 'Claim Redeem (A4b)';

  @override
  String get debugScreenClaimProbe => 'Claim Probe (A4c/A4d)';

  @override
  String get consentListTitle => 'Who can see your record';

  @override
  String get consentSectionPending => 'Pending requests';

  @override
  String get consentSectionActive => 'Active';

  @override
  String get consentSectionRevoked => 'Revoked & expired';

  @override
  String get consentEmptyTitle => 'You haven\'t shared your record yet';

  @override
  String get consentEmptyBody =>
      'Grant a doctor or facility access when you\'re ready — you stay in control and can revoke anytime.';

  @override
  String get consentGrantCta => 'Grant access';

  @override
  String get consentStatusActive => 'Active';

  @override
  String get consentStatusPending => 'Pending';

  @override
  String get consentStatusRevoked => 'Revoked';

  @override
  String get consentScopeWhole => 'Whole record';

  @override
  String get consentCategoryLabs => 'Lab results';

  @override
  String get consentCategoryPrescriptions => 'Prescriptions';

  @override
  String get consentCategoryEncounters => 'Visits';

  @override
  String get consentCategoryImaging => 'Imaging';

  @override
  String get consentRevokeCta => 'Revoke';

  @override
  String consentRevokeConfirmTitle(String target) {
    return 'Revoke access for $target?';
  }

  @override
  String get consentRevokeConfirmBody => 'They\'ll lose access immediately.';

  @override
  String consentRevokeSuccess(String target) {
    return 'Access revoked. $target can no longer view your record.';
  }

  @override
  String get consentActionError => 'Something went wrong. Please try again.';

  @override
  String get consentOfflineQueued =>
      'You\'re offline — this change is saved and will apply when you reconnect.';

  @override
  String consentProviderRequestLabel(String provider, String scope) {
    return '$provider is requesting access to your $scope.';
  }

  @override
  String get consentApproveCta => 'Approve';

  @override
  String get consentDenyCta => 'Deny';

  @override
  String get consentAuditFooter =>
      'Every change here is recorded in your access history.';

  @override
  String get consentGrantFlowTargetStep => 'Who are you sharing with?';

  @override
  String get consentGrantFlowScopeStep => 'What can they see?';

  @override
  String get consentGrantFlowExpiryStep => 'Until when? (optional)';

  @override
  String get consentGrantFlowExpiryPicker => 'Choose an expiry date';

  @override
  String get consentGrantFlowConfirmStep => 'Review and confirm';

  @override
  String get consentGrantSegmentProviders => 'Doctor & staff';

  @override
  String get consentGrantSegmentFacilities => 'Facility';

  @override
  String get consentGranteeSearchLabel => 'Search by name';

  @override
  String get consentGranteeSearchMinCharsHelper =>
      'Type at least 3 letters of their name.';

  @override
  String get consentGranteeSearchFacilityHelper => 'Type a facility name.';

  @override
  String get consentGranteeSearchEmpty => 'No one found — check the spelling.';

  @override
  String get consentGranteeSearchRateLimited =>
      'You\'ve searched a lot just now. Wait a moment, then try again.';

  @override
  String get consentGranteeSearchRetry => 'Retry';

  @override
  String consentGranteeSelectedSemantics(String name) {
    return 'Selected: $name';
  }

  @override
  String get consentScopeCategoryOption => 'One category';

  @override
  String get consentGrantContinue => 'Continue';

  @override
  String get consentGrantBack => 'Back';

  @override
  String get consentGrantNoExpiry => 'No expiry';

  @override
  String get consentGrantClearExpiry => 'Clear expiry date';

  @override
  String get consentGrantConfirmTarget => 'Sharing with';

  @override
  String get consentGrantConfirmScope => 'They can see';

  @override
  String get consentGrantConfirmExpiry => 'Until';

  @override
  String get facilityTypeHospital => 'Hospital';

  @override
  String get facilityTypeClinic => 'Clinic';

  @override
  String get facilityTypeLab => 'Lab';

  @override
  String get facilityTypePharmacy => 'Pharmacy';

  @override
  String get consentUnnamedGrantee => 'A provider';

  @override
  String get claimA4aTitle => 'Set your password';

  @override
  String get claimA4aBody =>
      'Your clinic created your record. Choose a password to finish setting up your account.';

  @override
  String get claimA4aCta => 'Set password and continue';

  @override
  String get claimA4aExpiredError =>
      'This temporary password has expired — ask your clinic to reissue it.';

  @override
  String get claimA4bTitle => 'Claim your health record';

  @override
  String get claimCodeLabel => 'Claim code';

  @override
  String get claimCodeHelper => 'On the slip from your clinic.';

  @override
  String get claimCompleteDetailsTitle => 'Complete your details';

  @override
  String get claimA4bCta => 'Claim and continue';

  @override
  String get claimInvalidCodeError =>
      'That claim code isn\'t valid or has expired. Check the slip or ask your clinic.';

  @override
  String get claimA4bSuccess => 'Your record is now linked to your account.';

  @override
  String get claimA4cTitle => 'Is this your account?';

  @override
  String get claimA4cBody =>
      'We found an existing record that may be yours. Confirm with the code your clinic gave you.';

  @override
  String get claimA4cYesThisIsMe => 'Yes, this is me';

  @override
  String get claimA4cNotMine => 'No, not mine';

  @override
  String get claimA4cEnterCode => 'Enter your claim code';

  @override
  String get claimA4cCta => 'Claim my record';

  @override
  String get claimWrongOnceError => 'That code didn\'t match. Try again.';

  @override
  String get claimAdminReviewTitle => 'We couldn\'t verify this';

  @override
  String get claimAdminReviewBody =>
      'For your security, this needs an admin review before it can be linked — we\'ve flagged it.';

  @override
  String claimRateLimited(int seconds) {
    return 'Please wait ${seconds}s before trying again.';
  }

  @override
  String get claimAlreadyRegistered => 'This email is already registered.';

  @override
  String get claimLogInInstead => 'Log in instead';

  @override
  String get claimResetPassword => 'Reset password';

  @override
  String get claimMaskedAnnounce => 'masked';

  @override
  String get claimGenericError => 'Something went wrong. Please try again.';

  @override
  String get claimOfflineError => 'You\'re offline — try again when connected.';

  @override
  String get claimCompleteCta => 'Continue';

  @override
  String get claimNoAccountYet => 'Don\'t have a claim code?';

  @override
  String get timelineProvisional => 'Provisional';

  @override
  String timelineProvisionalStatus(String status) {
    return 'Provisional · $status';
  }

  @override
  String get timelineTitle => 'Records';

  @override
  String get timelineAddRecordCta => 'Add a record';

  @override
  String get timelineEmptyTitle => 'Your health record starts here';

  @override
  String get timelineEmptyBody =>
      'When you visit a clinic, get a test, or add your own note, it appears on this timeline. Nothing has been added yet.';

  @override
  String get timelineLoadError =>
      'Couldn\'t load this timeline. Check your connection and tap Retry.';

  @override
  String get timelineRetry => 'Retry';

  @override
  String get timelineOfflineBanner =>
      'You\'re offline — your card, profile and recent timeline are shown from your last visit. New results and reports need a connection.';

  @override
  String get timelineLayoutLabel => 'Layout';

  @override
  String get timelineLayoutUnified => 'Timeline';

  @override
  String get timelineLayoutGrouped => 'By visit';

  @override
  String get timelineLayoutSectioned => 'By type';

  @override
  String get timelineFiltersLabel => 'Filters';

  @override
  String get timelineFilterDate => 'Date';

  @override
  String get timelineFilterFacility => 'Facility';

  @override
  String get timelineClearFilters => 'Clear filters';

  @override
  String get timelineTypeEncounter => 'Visits';

  @override
  String get timelineTypeReport => 'Reports';

  @override
  String get timelineTypePrescription => 'Prescriptions';

  @override
  String get timelineTypeVital => 'Vitals';

  @override
  String get timelineTypeSelfReported => 'Added by you';

  @override
  String get timelineSelfAuthoredBadge => 'Added by you · self-reported';

  @override
  String get timelineVaultLockedTitle => 'Protected record';

  @override
  String get timelineVaultLockedHint => 'Locked · tap to unlock';

  @override
  String get timelineVaultItemBadge => 'Vault item';

  @override
  String timelineOccurredOn(String date) {
    return '$date';
  }

  @override
  String get timelineNoDate => 'No date';

  @override
  String get timelineUnknownFacility => 'No facility recorded';

  @override
  String get timelineFacilityGeneric => 'Care facility';

  @override
  String get timelineDetailNarrativeLabel => 'Notes';

  @override
  String get timelineDetailNoNarrative =>
      'No additional notes were recorded for this entry.';

  @override
  String get timelineDetailClose => 'Close';

  @override
  String get timelinePat05Block =>
      'This was recorded by your provider. Only they can change it. You can add your own note about it instead.';

  @override
  String get timelineDeleteConfirmTitle => 'Delete this note?';

  @override
  String get timelineDeleteConfirmBody =>
      'This removes the record you added. Records added by a provider can\'t be deleted. This can\'t be undone.';

  @override
  String get timelineDeleteConfirmAction => 'Delete';

  @override
  String get timelineDeleteSelfAuthoredCta => 'Delete';

  @override
  String get timelineAddSheetTitle => 'Add a record';

  @override
  String get timelineAddSheetAttachLabel => 'Attach this note to';

  @override
  String get timelineAddSheetNewVisit => 'A new visit';

  @override
  String get timelineAddSheetNoVisit => 'No visit';

  @override
  String get timelineAddSheetExistingVisit => 'A visit you added';

  @override
  String get timelineAddSheetNoteLabel => 'Your note';

  @override
  String get timelineAddSheetNoteHint =>
      'Describe what you\'d like to add to your record.';

  @override
  String get timelineAddSheetSave => 'Save note';

  @override
  String get timelineAddSheetComingSoon =>
      'Adding your own visits and notes to your record is coming in a later update — provider-recorded entries appear here automatically today.';

  @override
  String get debugScreenTimeline => 'Patient · Records timeline';

  @override
  String get medicalInfoTitle => 'Medical info';

  @override
  String get medicalInfoProviderLayerTitle => 'Recorded by your provider';

  @override
  String get medicalInfoAddedByYouLayerTitle => 'Added by you';

  @override
  String get medicalInfoProviderEmpty =>
      'No allergies or conditions recorded by a provider yet.';

  @override
  String get medicalInfoAddedByYouEmpty =>
      'You haven\'t added anything yet — tap Add.';

  @override
  String get medicalInfoLoadError =>
      'Couldn\'t load your medical info. Check your connection and tap Retry.';

  @override
  String get medicalInfoRetry => 'Retry';

  @override
  String get medicalInfoSaved => 'Saved.';

  @override
  String get medicalInfoQueuedOffline =>
      'You\'re offline — your change is saved and will sync when you\'re back online.';

  @override
  String get medicalInfoAddAllergyCta => 'Add allergy';

  @override
  String get medicalInfoAddConditionCta => 'Add condition';

  @override
  String get medicalInfoSetBloodGroupCta => 'Set blood group';

  @override
  String get medicalInfoProviderBadge => 'Recorded by your provider';

  @override
  String get medicalInfoSelfBadge => 'Added by you · self-reported';

  @override
  String get medicalInfoProvenanceTitle => 'Where this came from';

  @override
  String get medicalInfoProvenanceRecordedBy => 'Recorded by';

  @override
  String get medicalInfoProvenanceFacility => 'At';

  @override
  String get medicalInfoProvenanceVisit => 'During your visit on';

  @override
  String get medicalInfoProvenanceUnknownRecorder => 'A provider';

  @override
  String get medicalInfoProvenanceNoVisit => 'Not linked to a specific visit';

  @override
  String medicalInfoPat05Block(String recorder, String facility, String date) {
    return 'This was recorded by $recorder at $facility on $date. Only they can change it. You can add your own note about it instead.';
  }

  @override
  String get medicalInfoNotesLabel => 'Notes';

  @override
  String get medicalInfoNoNote => 'No note was recorded.';

  @override
  String get medicalInfoDeleteConfirmTitle => 'Delete this note?';

  @override
  String medicalInfoDeleteConfirmBody(String label) {
    return 'This removes the record you added ($label). Records added by a provider can\'t be deleted. This can\'t be undone.';
  }

  @override
  String get medicalInfoDeleteConfirmAction => 'Delete';

  @override
  String get medicalInfoDeleteCta => 'Delete';

  @override
  String get medicalInfoEditCta => 'Edit';

  @override
  String get medicalInfoAddAllergyTitle => 'Add allergy';

  @override
  String get medicalInfoAddConditionTitle => 'Add condition';

  @override
  String get medicalInfoSetBloodGroupTitle => 'Set blood group';

  @override
  String get medicalInfoEditFactTitle => 'Edit this note';

  @override
  String get medicalInfoSearchAllergyHint => 'Search allergies…';

  @override
  String get medicalInfoSearchConditionHint => 'Search conditions…';

  @override
  String get medicalInfoSearchLabel => 'Find it in the list';

  @override
  String get medicalInfoSearchTypeMore => 'Keep typing to search…';

  @override
  String get medicalInfoSearchNoResults =>
      'No matches. Add it as a note below.';

  @override
  String get medicalInfoOtherNotListed => 'Can\'t find it? Add it as a note';

  @override
  String get medicalInfoFreeNoteLabel => 'Describe it';

  @override
  String get medicalInfoFreeNoteHint =>
      'e.g. a specific medicine or food not in the list';

  @override
  String get medicalInfoNoteOptionalLabel => 'Add a note (optional)';

  @override
  String get medicalInfoClinicalStatusLabel => 'Status';

  @override
  String get medicalInfoStatusActive => 'Active';

  @override
  String get medicalInfoStatusInactive => 'Inactive';

  @override
  String get medicalInfoStatusResolved => 'Resolved';

  @override
  String get medicalInfoSelectedLabel => 'Selected';

  @override
  String get medicalInfoBloodGroupLabel => 'Blood group';

  @override
  String get medicalInfoBloodGroupHint => 'e.g. O+, A−, B+, AB−';

  @override
  String get medicalInfoSaveCta => 'Save';

  @override
  String get medicalInfoSaveError =>
      'Couldn\'t save this right now. Please try again in a moment.';

  @override
  String get medicalInfoCancelCta => 'Cancel';

  @override
  String get medicalInfoDetailClose => 'Close';

  @override
  String get medicalInfoValidationEmpty =>
      'Pick an item from the list, or add it as a note.';

  @override
  String get medicalInfoUnknownDate => 'an earlier date';

  @override
  String get medicalInfoUnknownFacility => 'their facility';

  @override
  String get debugScreenMedicalInfo => 'Patient · Medical info';

  @override
  String get trendsTitle => 'Your vitals & trends';

  @override
  String get trendsVitalsHeading => 'Your vitals';

  @override
  String get trendsEmptyTitle => 'No trends to show yet';

  @override
  String get trendsEmptyBody =>
      'Need at least 2 readings to show a trend. As your vitals and results build up, graphs appear here.';

  @override
  String get trendsLoadError =>
      'Couldn\'t load your trends. Check your connection and tap Retry.';

  @override
  String get trendsSeriesError =>
      'Couldn\'t load this trend right now. Please try again in a moment.';

  @override
  String get trendsOfflineHint => 'Trends need a connection to load.';

  @override
  String get trendsRetry => 'Retry';

  @override
  String get trendsOutOfRange => 'Out of range';

  @override
  String get trendsRangeLabel => 'Time range';

  @override
  String get trendsRangeWeek => '1W';

  @override
  String get trendsRangeMonth => '1M';

  @override
  String get trendsRangeThreeMonths => '3M';

  @override
  String get trendsRangeYear => '1Y';

  @override
  String get trendsStatLow => 'Low';

  @override
  String get trendsStatAvg => 'Average';

  @override
  String get trendsStatHigh => 'High';

  @override
  String get trendsReadingsHeading => 'Readings';

  @override
  String get trendsNoDate => 'Date not recorded';

  @override
  String trendsReadingCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count readings',
      one: '1 reading',
    );
    return '$_temp0';
  }

  @override
  String get homeTrendsHeading => 'Your trends';

  @override
  String get homeTrendsSeeAll => 'See all';

  @override
  String get debugScreenTrends => 'Patient · Trends hub';

  @override
  String get debugScreenTrendDetail => 'Patient · Trend detail (HR)';

  @override
  String get reportsTitle => 'Reports';

  @override
  String get reportsEmptyBody =>
      'No reports yet — they\'ll appear here once a lab or clinic publishes one for you.';

  @override
  String get reportsLoadError =>
      'Couldn\'t load your reports. Check your connection and tap Retry.';

  @override
  String get reportsRetry => 'Retry';

  @override
  String get reportsOpenError =>
      'Couldn\'t open this file. The link may have expired — pull to refresh, then try again.';

  @override
  String get reportsOpen => 'Open report';

  @override
  String get reportsDownloadOffline => 'Download for offline';

  @override
  String get reportsDownloadedForOffline =>
      'Saved for offline. It\'ll open without a connection.';

  @override
  String get reportsExportSummary => 'Export summary';

  @override
  String get reportsSaveCardPdf => 'Save card as PDF';

  @override
  String get reportsExportTooltip => 'Export';

  @override
  String get reportsRowActionsTooltip => 'Report actions';

  @override
  String get reportsUntitled => 'Untitled report';

  @override
  String get reportsSourceGeneric => 'From your provider';

  @override
  String get reportsExportError =>
      'Couldn\'t create the PDF. Please try again in a moment.';

  @override
  String get reportsExportNoIdentity =>
      'Add your health profile first to export a PDF.';

  @override
  String get reportsSummaryDocTitle => 'Wumi Health — Record Summary';

  @override
  String reportsSummaryGeneratedOn(String date) {
    return 'Generated on $date';
  }

  @override
  String get reportsSummarySectionReports => 'Report files';

  @override
  String get reportsSummaryFooter =>
      'This summary was generated by the patient from Wumi Health. It lists the patient\'s own report files and identity; it is not a clinical document.';

  @override
  String get reportsViewerTitle => 'Report';

  @override
  String get reportsViewerUnsupported =>
      'This file type can\'t be previewed in the app. Use the share menu to open it elsewhere.';

  @override
  String get debugScreenReports => 'Patient · Reports list';

  @override
  String get accessHistoryTitle => 'Access history';

  @override
  String get accessHistoryEmpty =>
      'No one has accessed this record yet. When a provider views it, you\'ll see exactly who and when.';

  @override
  String get accessHistoryEmptyFiltered =>
      'No access of this kind yet. Switch to All to see everything, or check back later.';

  @override
  String get accessHistoryLoadError =>
      'Couldn\'t load your access history. Check your connection and tap Retry.';

  @override
  String get accessHistoryRetry => 'Retry';

  @override
  String get accessHistoryLoadMore => 'Show more';

  @override
  String get accessHistoryBreakGlassBanner =>
      'Emergency access — tap a highlighted entry for details.';

  @override
  String get accessHistoryEmergencyChip => 'Emergency access';

  @override
  String get accessHistoryFilterAll => 'All';

  @override
  String get accessHistoryFilterViews => 'Views';

  @override
  String get accessHistoryFilterChanges => 'Changes';

  @override
  String get accessHistoryFilterEmergency => 'Emergency';

  @override
  String accessHistoryReceiptLine(String actor, String action) {
    return '$actor $action';
  }

  @override
  String accessHistoryActorFull(String name, String role, String facility) {
    return '$name ($role · $facility)';
  }

  @override
  String accessHistoryActorRole(String name, String role) {
    return '$name ($role)';
  }

  @override
  String accessHistoryActorFacility(String name, String facility) {
    return '$name ($facility)';
  }

  @override
  String get accessHistoryUnknownActor => 'Someone';

  @override
  String get accessHistoryActionViewed => 'viewed your record';

  @override
  String get accessHistoryActionAdded => 'added to your record';

  @override
  String get accessHistoryActionUpdated => 'updated your record';

  @override
  String get accessHistoryActionRemoved => 'removed part of your record';

  @override
  String get accessHistoryActionBreakGlass =>
      'used emergency access to your record';

  @override
  String get accessHistoryActionConsentChange =>
      'changed who can access your record';

  @override
  String get debugScreenAccessHistory => 'Patient · Access history';

  @override
  String get vaultGateTitle => 'Your Vault';

  @override
  String get vaultRevealSheetTitle => 'Unlock to view this record';

  @override
  String get vaultRevealClose => 'Close';

  @override
  String get vaultGateSubtitle => 'Unlock to view your most sensitive records.';

  @override
  String get vaultGateBiometricCta => 'Unlock with fingerprint';

  @override
  String get vaultGateEnterPin => 'Enter your 6-digit PIN';

  @override
  String get vaultGateBiometricReason => 'Unlock your Wumi Health Vault';

  @override
  String get vaultGateForgotPin => 'Forgot PIN?';

  @override
  String get vaultGateUseBiometric => 'Use fingerprint instead';

  @override
  String vaultPinWrong(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tries left',
      one: '1 try left',
    );
    return 'That PIN didn\'t match. $_temp0, or reset your PIN.';
  }

  @override
  String get vaultPinLocked =>
      'Too many tries. Your Vault is locked for a few minutes — reset your PIN to get back in sooner.';

  @override
  String get vaultUnlockError =>
      'Couldn\'t unlock your Vault right now. Please try again in a moment.';

  @override
  String get vaultOffline => 'Vault needs a connection to unlock.';

  @override
  String get vaultSetPinTitle => 'Set your Vault PIN';

  @override
  String get vaultSetPinBody =>
      'Choose a 6-digit PIN. You\'ll use it to unlock your Vault when fingerprint isn\'t available.';

  @override
  String get vaultSetPinEnterLabel => 'New PIN';

  @override
  String get vaultSetPinConfirmLabel => 'Confirm PIN';

  @override
  String get vaultSetPinConfirmPrompt => 'Enter the same PIN again';

  @override
  String get vaultSetPinMismatch =>
      'Those PINs don\'t match. Try entering them again.';

  @override
  String get vaultSetPinTooSimple =>
      'Avoid an obvious PIN like 000000 or 123456.';

  @override
  String get vaultSetPinCta => 'Set Vault PIN';

  @override
  String get vaultSetPinSuccess => 'Vault PIN set.';

  @override
  String get vaultResetPinTitle => 'Reset your Vault PIN';

  @override
  String vaultResetPinBody(String email) {
    return 'We sent a 6-digit code to $email. Enter it, then choose a new PIN. Your current PIN stops working once you set a new one.';
  }

  @override
  String get vaultResetPinCodeLabel => 'Reset code';

  @override
  String get vaultResetPinCta => 'Reset PIN';

  @override
  String get vaultResetPinConfirmTitle => 'Reset your Vault PIN?';

  @override
  String vaultResetPinConfirmBody(String email) {
    return 'We\'ll send a code to $email to set a new 6-digit PIN. Your current PIN stops working once you set a new one.';
  }

  @override
  String get vaultResetPinConfirmCta => 'Send code';

  @override
  String get vaultResetCodeWrong =>
      'That code is incorrect or expired. Check the latest email and try again.';

  @override
  String get vaultResetNoEmail =>
      'We couldn\'t find your email to send a reset code. Please sign in again.';

  @override
  String get vaultResetPinBodyPassword =>
      'Forgot your Vault PIN? Confirm your account password to set a new 6-digit PIN. Your current PIN stops working once you set a new one.';

  @override
  String get vaultResetPinPasswordLabel => 'Account password';

  @override
  String get vaultResetPinNewLabel => 'New PIN';

  @override
  String get vaultResetPinWrongPassword =>
      'That password is incorrect. Check it and try again.';

  @override
  String get vaultChangePinRequiresProof =>
      'For your security, confirm your current PIN or account password to change your Vault PIN.';

  @override
  String get vaultEnableBiometricLabel => 'Unlock with fingerprint next time';

  @override
  String get vaultListTitle => 'Your Vault';

  @override
  String get vaultListEmptyTitle => 'Your Vault is empty';

  @override
  String get vaultListEmptyBody =>
      'Add a sensitive record from its menu to keep it behind an extra lock.';

  @override
  String get vaultListLoadError =>
      'Couldn\'t load your Vault. Check your connection and tap Retry.';

  @override
  String get vaultListRetry => 'Retry';

  @override
  String get vaultItemEncounter => 'Protected visit';

  @override
  String get vaultItemReport => 'Protected report';

  @override
  String get vaultItemObservation => 'Protected result';

  @override
  String get vaultItemMedication => 'Protected prescription';

  @override
  String get vaultItemAllergy => 'Protected allergy';

  @override
  String get vaultItemCondition => 'Protected condition';

  @override
  String get vaultItemAttachment => 'Protected file';

  @override
  String vaultItemAddedOn(String date) {
    return 'Added $date';
  }

  @override
  String get vaultRemoveCta => 'Remove from Vault';

  @override
  String get vaultRemoveConfirmTitle => 'Remove from Vault?';

  @override
  String vaultRemoveConfirmBody(String item) {
    return '$item will no longer need the extra Vault lock to view. It stays in your record.';
  }

  @override
  String get vaultRemoveConfirmCta => 'Remove';

  @override
  String get vaultRemoveSuccess => 'Removed from Vault.';

  @override
  String get vaultLocked =>
      'Your Vault re-locked. Unlock again to make changes.';

  @override
  String get vaultAddToVaultCta => 'Add to Vault';

  @override
  String get vaultAddSuccess =>
      'Added to Vault. It\'s now behind an extra lock.';

  @override
  String get vaultLockNowCta => 'Lock vault';

  @override
  String get vaultLockRecordCta => 'Lock this record';

  @override
  String get vaultLockedSnack =>
      'Vault locked. Protected records need your PIN again.';

  @override
  String get vaultActionError =>
      'Couldn\'t update your Vault right now. Please try again in a moment.';

  @override
  String get debugScreenVaultGate => 'Patient · Vault (unlock gate)';

  @override
  String get debugScreenVaultPinSet => 'Patient · Vault PIN (set)';

  @override
  String get debugScreenVaultPinReset => 'Patient · Vault PIN (reset)';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSectionAppearance => 'Appearance';

  @override
  String get settingsAppearanceSubtitle => 'Theme and light or dark mode';

  @override
  String get settingsSectionSecurity => 'Security';

  @override
  String get settingsSecuritySubtitle => 'Sign-in, biometrics and session';

  @override
  String get appearanceTitle => 'Appearance';

  @override
  String get appearanceThemeHeading => 'Theme';

  @override
  String get appearanceModeHeading => 'Mode';

  @override
  String get appearanceModeLight => 'Light';

  @override
  String get appearanceModeDark => 'Dark';

  @override
  String get appearanceModeSystem => 'System';

  @override
  String get appearanceThemeSelected => 'Selected';

  @override
  String get appearancePreviewLabel => 'Preview';

  @override
  String get debugScreenSettings => 'Patient · Settings (hub)';

  @override
  String get debugScreenAppearance => 'Patient · Appearance (theme picker)';

  @override
  String get clinicianLookupTitle => 'Find patient';

  @override
  String get clinicianLookupScanCta => 'Scan health card';

  @override
  String get clinicianLookupScanSubtitle =>
      'Scan the patient\'s QR health card to open their record';

  @override
  String get clinicianLookupOr => 'or enter a CNIC';

  @override
  String get clinicianLookupCnicLabel => 'CNIC';

  @override
  String get clinicianLookupCnicHelper =>
      '13 digits — shown as XXXXX-XXXXXXX-X';

  @override
  String get clinicianLookupCnicInvalid => 'Enter a 13-digit CNIC.';

  @override
  String get clinicianLookupLookUp => 'Look up';

  @override
  String clinicianLookupAppId(String appId) {
    return 'App ID $appId';
  }

  @override
  String get clinicianLookupChipUnclaimed => 'Unclaimed';

  @override
  String get clinicianLookupChipActive => 'Active account';

  @override
  String get clinicianLookupStartEncounter => 'Start encounter';

  @override
  String get clinicianLookupOpenExisting => 'Open existing record';

  @override
  String get clinicianLookupRegisterNew => 'Register new patient';

  @override
  String get clinicianLookupRegisterPrompt =>
      'Patient not registered? Register new';

  @override
  String get clinicianLookupNotFoundTitle => 'No patient found';

  @override
  String get clinicianLookupNotFoundBody =>
      'No patient found for that CNIC. Check the number, or register a new patient.';

  @override
  String get clinicianLookupError =>
      'Couldn\'t look up this patient. Check your connection and tap Retry.';

  @override
  String get clinicianRetry => 'Retry';

  @override
  String get clinicianPurposeTitle => 'Why are you accessing this record?';

  @override
  String get clinicianPurposeTreatment => 'Treatment';

  @override
  String get clinicianPurposeEmergency => 'Emergency';

  @override
  String get clinicianPurposeAdministrative => 'Administrative';

  @override
  String get clinicianPurposeContinue => 'Open record';

  @override
  String get clinicianOpenFailed =>
      'Couldn\'t open this record right now. Check your connection and try again.';

  @override
  String get clinicianScanTitle => 'Scan health card';

  @override
  String get clinicianScanInstruction =>
      'Point the camera at the patient\'s QR health card.';

  @override
  String get clinicianScanCameraDeniedTitle => 'Camera access is off';

  @override
  String get clinicianScanCameraDeniedBody =>
      'Camera access is off. Enable it in Settings to scan, or enter a CNIC instead.';

  @override
  String get clinicianScanEnterCnic => 'Enter CNIC';

  @override
  String get clinicianRecordTitle => 'Patient record';

  @override
  String get clinicianRecordOpenedNote =>
      'Record opened for treatment. The full clinical summary and cross-facility history arrive in the next update.';

  @override
  String get clinicianRecordSectionIdentity => 'Identity';

  @override
  String get clinicianRecordDob => 'Date of birth';

  @override
  String get clinicianRecordGender => 'Gender';

  @override
  String get clinicianRecordCnic => 'CNIC';

  @override
  String get clinicianRecordPrivateBadge => 'Private';

  @override
  String get clinicianRecordEmpty =>
      'No records at any facility yet. Anything you document now becomes the start of this patient\'s history.';

  @override
  String get clinicianRecordLoadError =>
      'Couldn\'t load this record. Check your connection and tap Retry.';

  @override
  String get clinicianRecordRetry => 'Retry';

  @override
  String get clinicianSummarySectionAllergies => 'Allergies';

  @override
  String get clinicianSummarySectionProblems => 'Active problems';

  @override
  String get clinicianSummarySectionMedications => 'Current medications';

  @override
  String get clinicianSummarySectionResults => 'Recent results';

  @override
  String get clinicianSummarySectionHistory => 'History';

  @override
  String get clinicianSummaryAllergyFlag => 'Allergy';

  @override
  String get clinicianSummaryConfirmed => 'Confirmed';

  @override
  String get clinicianSummaryUnconfirmed => 'Unconfirmed';

  @override
  String get clinicianSummaryUnspecifiedFact => 'Recorded (see full record)';

  @override
  String get clinicianSummaryNone => 'None recorded.';

  @override
  String get clinicianSummaryRestricted => 'Restricted — request access';

  @override
  String get clinicianRegisterTitle => 'Register patient';

  @override
  String get clinicianRegisterGivenName => 'Given name';

  @override
  String get clinicianRegisterFamilyName => 'Family name';

  @override
  String get clinicianRegisterDob => 'Date of birth';

  @override
  String get clinicianRegisterGender => 'Gender';

  @override
  String get clinicianGenderMale => 'Male';

  @override
  String get clinicianGenderFemale => 'Female';

  @override
  String get clinicianGenderOther => 'Other';

  @override
  String get clinicianRegisterPhone => 'Phone';

  @override
  String get clinicianRegisterPhoneInvalid =>
      'Enter a valid Pakistani phone number.';

  @override
  String get clinicianRegisterEmail => 'Email (optional)';

  @override
  String get clinicianRegisterEmailNote =>
      'No email — we\'ll generate a printed claim code for the patient.';

  @override
  String get clinicianRegisterEmailPathNote =>
      'With an email, the patient gets a sign-in email to claim their record.';

  @override
  String get clinicianRegisterRequired => 'Required';

  @override
  String get clinicianRegisterUnverifiedChip => 'unverified';

  @override
  String get clinicianRegisterSuccessTitle => 'Patient registered';

  @override
  String clinicianRegisterSuccessPrinted(String code) {
    return 'Give the patient this claim code to sign up: $code';
  }

  @override
  String clinicianRegisterSuccessEmail(String code) {
    return 'This patient will get a sign-in email. Until automated email delivery is wired (email gateway), give them this claim code to sign up: $code';
  }

  @override
  String get clinicianRegisterDone => 'Done';

  @override
  String get clinicianRegisterError =>
      'Couldn\'t register this patient. Check your connection and try again.';

  @override
  String get clinicianRegisterAlreadyActiveTitle =>
      'This CNIC already has an active account';

  @override
  String get clinicianRegisterAlreadyActiveBody =>
      'A patient with this CNIC already has an active account. Open their existing record instead of registering a new one.';

  @override
  String get clinicianRegisterOpenExisting => 'Open existing record';

  @override
  String get clinicianRegisterDuplicateTitle =>
      'We found a record for this CNIC';

  @override
  String get clinicianRegisterDuplicateBody =>
      'A record already exists for this CNIC and hasn\'t been claimed yet. Open it to check whether it\'s your patient\'s record. Your patient can claim it themselves in the Wumi Health app using their CNIC.';

  @override
  String get clinicianRegisterDuplicateProbe => 'Check this record';

  @override
  String get clinicianRegisterPendingSync =>
      'Pending sync — saved offline, will sync when connected.';

  @override
  String get clinicianRegisterPendingSyncWithPhoto =>
      'Pending sync — saved offline, will sync when connected. Photo upload requires a connection and was not queued.';

  @override
  String get clinicianPhotoAdd => 'Add patient photo';

  @override
  String get clinicianPhotoRetake => 'Retake photo';

  @override
  String get clinicianPhotoCamera => 'Camera';

  @override
  String get clinicianPhotoGallery => 'Gallery';

  @override
  String get clinicianPhotoFailed => 'Couldn\'t add that photo. Try again.';

  @override
  String get debugClinicianSection => 'Clinician screens';

  @override
  String get debugScreenClinicianLookup =>
      'Clinician · Patient lookup (scan + CNIC)';

  @override
  String get debugScreenClinicianScan => 'Clinician · Scan health card';

  @override
  String get debugScreenClinicianRegister => 'Clinician · Register patient';

  @override
  String get debugScreenClinicianRecord =>
      'Clinician · Patient record (summary + history)';

  @override
  String get debugScreenClinicianBadge => 'Clinician · My provider badge';

  @override
  String get debugScreenScanProviderBadge => 'Patient · Scan provider badge';

  @override
  String get providerBadgeTitle => 'My provider badge';

  @override
  String get providerBadgeInstruction =>
      'Ask a patient to scan this to share their record with you.';

  @override
  String get providerBadgeReassurance =>
      'Your badge holds only a secure code — never patient data.';

  @override
  String get providerBadgeCodeLabel => 'Badge ID';

  @override
  String get providerBadgeQrSemanticsLabel =>
      'QR code for your provider badge. A patient scans it to share their record with you.';

  @override
  String get providerBadgeRegenerateCta => 'Regenerate badge';

  @override
  String get providerBadgeRegenerateConfirmTitle => 'Regenerate your badge?';

  @override
  String get providerBadgeRegenerateConfirmBody =>
      'Your current badge QR will stop working — anyone you\'ve shared it with must scan the new one.';

  @override
  String get providerBadgeRegenerateSuccess =>
      'New badge ready. Your old QR no longer works.';

  @override
  String get providerBadgeRegenerateError =>
      'Couldn\'t regenerate your badge. Check your connection and try again.';

  @override
  String get providerBadgeRegenerateRateLimited =>
      'You\'ve regenerated your badge several times. Wait a little while before trying again.';

  @override
  String get providerBadgeError =>
      'Couldn\'t load your badge. Check your connection and tap Retry.';

  @override
  String get providerBadgeRetry => 'Retry';

  @override
  String get providerBadgeCancel => 'Cancel';

  @override
  String get scanProviderBadgeTitle => 'Scan provider badge';

  @override
  String get scanProviderBadgeInstruction =>
      'Point the camera at the provider\'s badge to share your record with them.';

  @override
  String get scanProviderBadgeCameraDeniedTitle => 'Camera access is off';

  @override
  String get scanProviderBadgeCameraDeniedBody =>
      'Enable camera access in Settings to scan a provider\'s badge, or grant access from the directory instead.';

  @override
  String get scanProviderBadgeBack => 'Go back';

  @override
  String get scanProviderBadgeNotFoundTitle => 'Badge not recognized';

  @override
  String get scanProviderBadgeNotFoundBody =>
      'That badge didn\'t match an active provider. Ask them to show it again, or search the directory instead.';

  @override
  String get scanProviderBadgeError =>
      'Couldn\'t read that badge. Check your connection and try again.';

  @override
  String scanProviderBadgeConfirmTitle(String provider) {
    return 'Share your record with $provider?';
  }

  @override
  String get scanProviderBadgeConfirmBody =>
      'They\'ll be able to see your whole record while they\'re treating you. You can revoke this anytime in Manage access.';

  @override
  String get scanProviderBadgeConfirmShare => 'Share';

  @override
  String get scanProviderBadgeConfirmCancel => 'Cancel';

  @override
  String scanProviderBadgeGranted(String provider) {
    return 'Shared. $provider can now see your record.';
  }

  @override
  String get consentScanProviderBadgeCta => 'Scan a provider\'s badge';

  @override
  String get encounterTitle => 'New encounter';

  @override
  String encounterTitleFor(String name) {
    return 'New encounter · $name';
  }

  @override
  String get encounterSectionVisitType => 'Visit type';

  @override
  String get encounterSectionNote => 'Note';

  @override
  String get encounterSectionDiagnoses => 'Diagnoses';

  @override
  String get encounterSectionVitals => 'Vitals';

  @override
  String get encounterReasonLabel => 'Reason for visit';

  @override
  String get encounterReasonRequired => 'Add a reason for this visit.';

  @override
  String get encounterNoteLabel => 'Clinical note';

  @override
  String get encounterAssessmentLabel => 'Assessment & plan';

  @override
  String get encounterClassOutpatient => 'Outpatient';

  @override
  String get encounterClassEmergency => 'Emergency';

  @override
  String get encounterClassInpatient => 'Inpatient';

  @override
  String get encounterClassTelehealth => 'Telehealth';

  @override
  String get encounterDiagnosisSearchHint => 'Search ICD-10 or type…';

  @override
  String get encounterDiagnosisSearchError =>
      'Couldn\'t search diagnoses. Check your connection and try again.';

  @override
  String encounterDiagnosisFreeText(String query) {
    return 'Add \'$query\' (not listed)';
  }

  @override
  String get encounterDiagnosisEmpty => 'No diagnoses yet.';

  @override
  String get encounterVitalsAdd => 'Add a vital';

  @override
  String get encounterVitalOutOfRange => 'Out of range';

  @override
  String get encounterFinalizeCta => 'Finalize encounter';

  @override
  String get encounterAddendumCta => 'Add addendum';

  @override
  String get encounterChipDraft => 'Draft';

  @override
  String get encounterChipFinalized => 'Finalized';

  @override
  String get encounterChipAmended => 'Amended';

  @override
  String get encounterDraftSaved => 'Draft saved';

  @override
  String get encounterFinalizeConfirmTitle => 'Finalize this encounter?';

  @override
  String get encounterFinalizeConfirmBody =>
      'Once finalized, the note, diagnoses and vitals are locked. You can still add a timestamped addendum, but you can\'t edit what\'s here. Orders and prescriptions already placed are unaffected.';

  @override
  String get encounterFinalizeConfirmCta => 'Finalize';

  @override
  String get encounterFinalizedToast => 'Encounter finalized.';

  @override
  String get encounterDiscardAction => 'Discard draft';

  @override
  String get encounterDiscardConfirmTitle => 'Discard this draft?';

  @override
  String encounterDiscardConfirmBody(String name) {
    return 'This deletes the unsaved encounter for $name — notes, vitals, and any un-placed orders. Placed orders and prescriptions are already on the record and stay. This can\'t be undone.';
  }

  @override
  String get encounterDiscardConfirmCta => 'Discard';

  @override
  String get encounterAddendumTitle => 'Add an addendum';

  @override
  String get encounterAddendumHint =>
      'The finalized note stays unchanged; your addition is timestamped and attributed to you.';

  @override
  String get encounterAddendumSave => 'Add addendum';

  @override
  String get encounterAddendumSavedToast => 'Addendum added.';

  @override
  String get encounterErrorOffline =>
      'Couldn\'t save this right now. Your draft is kept — check your connection and try again.';

  @override
  String get encounterErrorLocked =>
      'This encounter is finalized — changes are locked. Add a timestamped addendum instead.';

  @override
  String get encounterErrorNotEditable =>
      'This encounter is already finalized — you can only add an addendum.';

  @override
  String get encounterErrorNotFound =>
      'This encounter no longer exists. Your draft is kept.';

  @override
  String get encounterErrorPermission =>
      'You don\'t have permission to document at this facility.';

  @override
  String get encounterErrorGeneric =>
      'Couldn\'t save this right now. Your draft is kept — check your connection and try again.';

  @override
  String get debugScreenClinicianEncounter => 'Clinician · Document encounter';

  @override
  String get recordDocumentEncounterCta => 'Document encounter';

  @override
  String encounterRestoreBanner(String name, String time) {
    return 'You have an unsaved encounter for $name from $time. Resume or discard?';
  }

  @override
  String get encounterRestoreResume => 'Resume';

  @override
  String get encounterRestoreDiscard => 'Discard';

  @override
  String get orderTitle => 'Order tests';

  @override
  String get orderSubtitle => 'in this encounter';

  @override
  String get orderSectionTests => 'Tests';

  @override
  String get orderSearchHint => 'Search tests (LOINC)…';

  @override
  String orderSelectedCount(int count) {
    return 'Selected · $count';
  }

  @override
  String get orderPanelTag => 'panel';

  @override
  String get orderRemoveTest => 'Remove test';

  @override
  String orderFreeTextAdd(String query) {
    return 'Add \'$query\' (not listed)';
  }

  @override
  String get orderTestsEmptyHint => 'Search and add the tests to order.';

  @override
  String get orderSectionPriority => 'Priority';

  @override
  String get orderPriorityRoutine => 'Routine';

  @override
  String get orderPriorityUrgent => 'Urgent';

  @override
  String get orderPriorityStat => 'STAT';

  @override
  String get orderSectionReason => 'Clinical reason';

  @override
  String get orderReasonHint => 'Why is this being ordered?';

  @override
  String get orderPatientFulfillTitle => 'Ask the patient to provide this';

  @override
  String get orderPatientFulfillSubtitle => 'Shows in their timeline to fulfil';

  @override
  String get orderSectionVisibility => 'Order visibility';

  @override
  String get orderVisibilityGlobal => 'All labs';

  @override
  String get orderVisibilityNamed => 'Specific labs';

  @override
  String get orderVisibilityNoLabs => 'No labs available to target.';

  @override
  String get orderVisibilityHint =>
      'Only the labs you choose will see this order.';

  @override
  String orderPlaceCta(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Place $count orders',
      one: 'Place 1 order',
      zero: 'Place order',
    );
    return '$_temp0';
  }

  @override
  String get orderPlacedToast => 'Test order placed — any lab can pick it up.';

  @override
  String get orderPlacedNamedToast =>
      'Test order placed — sent to the labs you chose.';

  @override
  String get orderSearchError =>
      'Couldn\'t search tests. Check your connection and try again.';

  @override
  String get orderErrorOffline =>
      'This needs a connection. Nothing was placed — try again when you\'re back online.';

  @override
  String get orderErrorLocked =>
      'This visit is finalized — you can\'t add orders to it. Start a new visit to order more.';

  @override
  String get orderErrorNotFound =>
      'Couldn\'t find this visit. Reopen the patient\'s record and try again.';

  @override
  String get orderErrorPermission =>
      'You don\'t have permission to order tests here.';

  @override
  String get orderErrorGeneric =>
      'Couldn\'t place the order right now. Check your connection and try again.';

  @override
  String get recordOrderTestCta => 'Order test';

  @override
  String get debugScreenClinicianOrderTest => 'Clinician · Order tests';

  @override
  String get timelineTypeOrderRequest => 'Requests';

  @override
  String get timelineTypeMedicationDispense => 'Dispensed';

  @override
  String get timelineOrderRequestBadge =>
      'Requested by your provider — add the result';

  @override
  String get prescribeTitle => 'Prescribe';

  @override
  String get prescribeSectionMedicine => 'Medicine';

  @override
  String get prescribeSectionDosage => 'Dosage';

  @override
  String get prescribeSectionAllergyCheck => 'Allergy check';

  @override
  String prescribeMarketSource(String country, String authority) {
    return '$country market · $authority';
  }

  @override
  String prescribeMarketProductDetail(String registration, String version) {
    return 'Registration $registration · Catalog $version';
  }

  @override
  String get prescribeMarketUnavailable =>
      'The verified market catalog is unavailable. The generic formulary remains separate.';

  @override
  String get prescribeMarketDispenseUnit => 'Dispense unit';

  @override
  String prescribeMarketReview(String route) {
    return 'I reviewed this product, strength, formulation, and route of $route.';
  }

  @override
  String prescribeMarketRoute(String route) {
    return 'Registered route · $route';
  }

  @override
  String get prescribeMarketSelectionExpired =>
      'The catalog changed or the product is unavailable. Search again before prescribing.';

  @override
  String get prescribeMarketSafetyRefusal =>
      'The safety or route check did not permit this prescription. Review the patient record and product before continuing.';

  @override
  String get prescribeSearchHint => 'Search medicines…';

  @override
  String get prescribeSourceGeneric => 'Generic · RxNorm';

  @override
  String get prescribeSourceFormulary => 'Formulary';

  @override
  String prescribeFreeTextAdd(String query) {
    return 'Add \'$query\' (not listed)';
  }

  @override
  String get prescribeRemoveMedicine => 'Remove medicine';

  @override
  String get prescribeDose => 'Dose';

  @override
  String get prescribeDoseHint => 'e.g. 500';

  @override
  String get prescribeUnit => 'Unit';

  @override
  String get prescribeUnitHint => 'mg';

  @override
  String get prescribeRoute => 'Route';

  @override
  String get prescribeRouteHint => 'e.g. oral';

  @override
  String get prescribeFrequency => 'Frequency';

  @override
  String get prescribeFrequencyHint => 'e.g. BD';

  @override
  String get prescribeDuration => 'Duration (days)';

  @override
  String get prescribeDurationHint => 'e.g. 7';

  @override
  String get prescribeDispense => 'Quantity';

  @override
  String get prescribeDispenseHint => 'e.g. 14';

  @override
  String get prescribeRefills => 'Refills';

  @override
  String get prescribeRefillsHint => 'e.g. 0';

  @override
  String get prescribeInstructions => 'Instructions (optional)';

  @override
  String get prescribeInstructionsHint => 'e.g. Take one tablet after food';

  @override
  String prescribeAllergiesOnFile(String allergens) {
    return 'Allergies on file: $allergens. Check before prescribing.';
  }

  @override
  String prescribeAllergyMatch(String allergens) {
    return 'Allergy risk — this may react with the patient\'s $allergens allergy. Review before prescribing.';
  }

  @override
  String get prescribeOverrideAck =>
      'I\'ve reviewed the allergy and am prescribing anyway';

  @override
  String prescribeOverrideReason(String allergens) {
    return 'Reviewed allergy match ($allergens) — prescriber judged the benefit outweighs the risk';
  }

  @override
  String get prescribeCta => 'Prescribe';

  @override
  String get prescribeCreatedToast =>
      'Prescription created. You can print or share the e-prescription now.';

  @override
  String get prescribePrintShare => 'Print / Share';

  @override
  String get prescribePrescriberFallback => 'Prescriber';

  @override
  String get prescribeSearchError =>
      'Couldn\'t search medicines. Check your connection and try again.';

  @override
  String get prescribeErrorOffline =>
      'Prescribing needs a connection. Nothing was saved — try again when you\'re back online.';

  @override
  String get prescribeErrorLocked =>
      'This visit is finalized — you can\'t add prescriptions to it. Start a new visit to prescribe.';

  @override
  String get prescribeErrorNotFound =>
      'Couldn\'t find this visit. Reopen the patient\'s record and try again.';

  @override
  String get prescribeErrorPermission =>
      'Prescribing is doctor-only. Ask a doctor on the care team.';

  @override
  String get prescribeErrorGeneric =>
      'Couldn\'t create the prescription right now. Check your connection and try again.';

  @override
  String get prescribePermissionDenied =>
      'Prescribing is doctor-only. Ask a doctor on the care team, or order tests / record vitals instead.';

  @override
  String get prescribeCheckingAllergies => 'Checking allergies…';

  @override
  String get prescribeAllergyCheckPending =>
      'Checking this patient\'s allergies before prescribing…';

  @override
  String get prescribeAllergyCheckFailed =>
      'Couldn\'t load this patient\'s allergies — can\'t safely prescribe.';

  @override
  String get prescribeAllergyCheckRetry => 'Retry';

  @override
  String get prescribeSectionVisibility => 'Send to';

  @override
  String get prescribeVisibilityHelper =>
      'Choose where the patient can fill this prescription.';

  @override
  String get prescribeVisibilityGlobal => 'All pharmacies';

  @override
  String get prescribeVisibilityTargeted => 'Selected pharmacies';

  @override
  String get prescribeVisibilityNamed => 'One pharmacy';

  @override
  String get prescribeVisibilityLoading => 'Loading pharmacies…';

  @override
  String get prescribeVisibilityEmpty => 'No pharmacies available yet.';

  @override
  String get prescribeVisibilityPickPrompt => 'Choose at least one pharmacy.';

  @override
  String get recordPrescribeCta => 'Prescribe';

  @override
  String get debugScreenClinicianPrescribe => 'Clinician · Prescribe';

  @override
  String get uploadTitle => 'View files';

  @override
  String get uploadCategoryQuestion => 'What is this?';

  @override
  String get uploadCategoryReport => 'Report';

  @override
  String get uploadCategoryScan => 'Scan';

  @override
  String get uploadCategoryReferral => 'Referral';

  @override
  String get uploadCategoryOther => 'Other';

  @override
  String get uploadAddFile => 'Add file (PDF or photo)';

  @override
  String get uploadSourcePdf => 'PDF document';

  @override
  String get uploadSourceCamera => 'Photo — camera';

  @override
  String get uploadSourceGallery => 'Photo — gallery';

  @override
  String uploadOnEncounter(int count) {
    return 'Files on this visit · $count';
  }

  @override
  String get uploadStatusPatientCanSee => 'patient can see it';

  @override
  String get uploadStatusCompressing => 'Compressing…';

  @override
  String uploadStatusCompressed(String size) {
    return 'compressed $size';
  }

  @override
  String uploadStatusUploading(String size) {
    return 'Uploading · $size';
  }

  @override
  String get uploadStatusFailed => 'Upload failed — tap retry';

  @override
  String get uploadRetry => 'Retry';

  @override
  String get uploadEmpty =>
      'No files on this visit yet. Add a report, scan or referral above.';

  @override
  String get uploadErrorTooLarge =>
      'That file is over 10 MB. Choose a smaller file, or a photo (we compress those for you).';

  @override
  String get uploadErrorOffline =>
      'Uploading needs a connection. Try again when you\'re back online.';

  @override
  String get uploadErrorLocked =>
      'This visit is finalized — you can\'t add files to it now.';

  @override
  String get uploadErrorPermission =>
      'You don\'t have access to upload for this patient.';

  @override
  String get uploadErrorIntegrity =>
      'Couldn\'t verify this upload. Please try again.';

  @override
  String get uploadErrorGeneric =>
      'Couldn\'t upload this file. Check your connection and try again.';

  @override
  String get uploadDialogOk => 'OK';

  @override
  String get uploadDuplicateExactTitle => 'Already uploaded';

  @override
  String get uploadDuplicateExactBody =>
      'This file has already been uploaded to this visit.';

  @override
  String get uploadDuplicateContentTitle => 'Same file, new name';

  @override
  String uploadDuplicateContentBody(String existingName) {
    return 'This file is already on this visit as ‘$existingName’. Do you still want to add it?';
  }

  @override
  String get uploadDuplicateAddAnyway => 'Add anyway';

  @override
  String get uploadDuplicateNameTitle => 'Name already used';

  @override
  String uploadDuplicateNameBody(String name) {
    return 'A file named ‘$name’ already exists on this visit. Please rename it first.';
  }

  @override
  String get uploadRename => 'Rename';

  @override
  String get uploadRenameTitle => 'Rename file';

  @override
  String get uploadRenameLabel => 'File name';

  @override
  String get uploadAddedNow => 'added now';

  @override
  String uploadAddedMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'added $count minutes ago',
      one: 'added 1 minute ago',
    );
    return '$_temp0';
  }

  @override
  String uploadAddedHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'added $count hours ago',
      one: 'added 1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String uploadAddedDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'added $count days ago',
      one: 'added 1 day ago',
    );
    return '$_temp0';
  }

  @override
  String uploadAddedExact(String dateTime) {
    return 'Added $dateTime';
  }

  @override
  String get recordUploadFileCta => 'View files';

  @override
  String get debugScreenClinicianUpload => 'Clinician · View files';

  @override
  String get photoUpdated => 'Photo updated.';

  @override
  String get photoChange => 'Change photo';

  @override
  String get photoSourceCamera => 'Camera';

  @override
  String get photoSourceGallery => 'Gallery';

  @override
  String get photoErrorPermission =>
      'You don\'t have access to set this patient\'s photo.';

  @override
  String get photoErrorGeneric =>
      'Couldn\'t update the photo. Check your connection and try again.';

  @override
  String get worklistFindPatientTitle => 'Find patient';

  @override
  String get worklistFindPatientSubtitle => 'Scan health card or enter CNIC';

  @override
  String get worklistStatTodayPatients => 'Seen today';

  @override
  String get worklistStatOpenOrders => 'Open orders';

  @override
  String get worklistStatDrafts => 'Draft encounters';

  @override
  String get worklistNeedsAttention => 'Needs attention';

  @override
  String get worklistSectionTodayPatients => 'Patients seen today';

  @override
  String get worklistSectionOpenOrders => 'My open orders';

  @override
  String get worklistEmptyTitle => 'No patients seen yet today';

  @override
  String get worklistEmptyBody =>
      'Scan a patient\'s health card or enter a CNIC to start. Patients you see today and your open orders will show here.';

  @override
  String get worklistOrdersEmpty => 'No open orders.';

  @override
  String get worklistDraftsEmpty =>
      'No draft encounters — start one from a patient\'s record.';

  @override
  String get worklistErrorTitle => 'Couldn\'t load your worklist';

  @override
  String get worklistErrorBody => 'Check your connection and tap Retry.';

  @override
  String get worklistRetry => 'Retry';

  @override
  String get worklistLoadError =>
      'Couldn\'t load your worklist. Check your connection and tap Retry.';

  @override
  String worklistDraftResume(String name) {
    return 'Resume: $name';
  }

  @override
  String worklistDraftStarted(String time) {
    return 'Draft encounter · started $time';
  }

  @override
  String get worklistDraftChip => 'Draft';

  @override
  String worklistOrderPlaced(String time) {
    return 'Placed $time · awaiting lab';
  }

  @override
  String worklistOrderPatientToProvide(String time) {
    return 'Patient to provide · placed $time';
  }

  @override
  String worklistPatientLastSeen(String time) {
    return 'last seen $time';
  }

  @override
  String get worklistPatientNewToday => 'new today';

  @override
  String get worklistCancelOrderTooltip => 'Cancel order';

  @override
  String get worklistCancelDialogTitle => 'Cancel this order?';

  @override
  String worklistCancelDialogBody(String test) {
    return '$test will no longer be available for a lab to fulfil. This is recorded on the encounter.';
  }

  @override
  String get worklistCancelConfirm => 'Cancel order';

  @override
  String get worklistCancelKeep => 'Keep order';

  @override
  String get worklistCancelError =>
      'Couldn\'t cancel this order. Check your connection and try again.';

  @override
  String get worklistCancelSuccess => 'Order cancelled.';

  @override
  String worklistFacilityChip(String facility) {
    return '$facility';
  }

  @override
  String get recordSharingSectionTitle => 'Record sharing';

  @override
  String get recordSharingSettingsSubtitle => 'Choose what providers can see';

  @override
  String get recordSharingIntro =>
      'Set your default for what providers can see. You can hide or share individual records anytime.';

  @override
  String get recordSharingPrivateTitle => 'Private';

  @override
  String get recordSharingRecommendedBadge => 'Recommended';

  @override
  String get recordSharingPrivateDescription =>
      'Providers see only what you\'ve granted and the current visit. Everything else stays hidden.';

  @override
  String get recordSharingOpenTitle => 'Open to my providers';

  @override
  String get recordSharingOpenDescription =>
      'A provider treating you can see your whole record. You can hide any single item.';

  @override
  String get recordSharingVaultRowTitle => 'Vault stays hidden in both';

  @override
  String get recordSharingVaultRowSubtitle => 'You reveal items individually';

  @override
  String get recordSharingSaved => 'Saved.';

  @override
  String get recordSharingStepUpTitle => 'Confirm it\'s you';

  @override
  String get recordSharingStepUpReason =>
      'Changing who can see your record is a sensitive change. Enter your password to confirm.';

  @override
  String get recordSharingStepUpFailed =>
      'That password didn\'t match. Your record sharing wasn\'t changed.';

  @override
  String get recordSharingError =>
      'Couldn\'t update record sharing. Please try again.';

  @override
  String get recordSharingOffline =>
      'You\'re offline. Connect to change record sharing.';

  @override
  String get perItemHideCta => 'Hide from providers';

  @override
  String get perItemRevealCta => 'Share with my provider';

  @override
  String get perItemHideConfirmTitle => 'Hide from providers?';

  @override
  String get perItemHideConfirmBody =>
      'Providers treating you won\'t see this until you share it again. Your care may be affected if you hide something relevant.';

  @override
  String get perItemHideConfirmAction => 'Hide';

  @override
  String get perItemHideConfirmKeep => 'Keep visible';

  @override
  String get perItemHiddenToast =>
      'Hidden. Providers can no longer see this unless you share it again.';

  @override
  String get perItemRevealedToast =>
      'Shared. Your provider can see this record for this visit.';

  @override
  String get perItemNotFound => 'This record is no longer available.';

  @override
  String get perItemError => 'Couldn\'t update. Please try again.';

  @override
  String get debugScreenRecordSharing => 'Record sharing (Private/Open)';

  @override
  String get careThreadTitle => 'Care thread';

  @override
  String careThreadVisitTitle(String date) {
    return 'Visit · $date';
  }

  @override
  String get careThreadSectionHeader => 'Care thread';

  @override
  String get careThreadLaterHeader => 'After';

  @override
  String get careThreadEarlierHeader => 'Before';

  @override
  String get careThreadCurrentLabel => 'This visit';

  @override
  String get careThreadTypeVisit => 'Visit';

  @override
  String get careThreadTypeFollowUp => 'Follow-up visit';

  @override
  String get careThreadTypePrescription => 'Prescription';

  @override
  String get careThreadTypeOrder => 'Ordered test';

  @override
  String get careThreadTypeResult => 'Result';

  @override
  String get careThreadEmpty =>
      'Nothing linked yet. Follow-ups, refills, and ordered tests from this visit will appear here.';

  @override
  String get careThreadLoadError =>
      'Couldn\'t load this care thread. Check your connection and tap Retry.';

  @override
  String get careThreadRetry => 'Retry';

  @override
  String get careThreadNameEpisode => 'Name this episode';

  @override
  String get careThreadNameEpisodeHint => 'e.g. Hypertension management';

  @override
  String get careThreadNameEpisodeSave => 'Save';

  @override
  String get careThreadCancel => 'Cancel';

  @override
  String get careThreadBookFollowUp => 'Book a follow-up';

  @override
  String get careThreadOrderTest => 'Order a test';

  @override
  String get careThreadRefill => 'Refill';

  @override
  String get careThreadEpisodeStarted => 'Episode saved.';

  @override
  String get careThreadActionError =>
      'Couldn\'t do that right now. Check your connection and try again.';

  @override
  String get debugScreenCareThread => 'Care thread (visit detail)';

  @override
  String get appointmentStatusBooked => 'Booked';

  @override
  String get appointmentStatusArrived => 'Arrived';

  @override
  String get appointmentStatusFulfilled => 'Completed';

  @override
  String get appointmentStatusCancelled => 'Cancelled';

  @override
  String get appointmentStatusNoshow => 'No-show';

  @override
  String get appointmentStatusPending => 'Awaiting confirmation';

  @override
  String get appointmentStatusWaitlist => 'Waitlisted';

  @override
  String get appointmentMarkerOverbooked => 'Overbooked';

  @override
  String get appointmentMarkerHoursChanged => 'Hours changed';

  @override
  String appointmentMarkerForDependent(String name) {
    return 'For $name';
  }

  @override
  String get appointmentMarkerForDependentGeneric => 'For a dependent';

  @override
  String appointmentMarkerMovedFrom(String when) {
    return 'Moved from $when';
  }

  @override
  String get appointmentMarkerMovedFromGeneric => 'Moved from an earlier time';

  @override
  String appointmentMarkerMovedTo(String when) {
    return 'Moved to $when';
  }

  @override
  String get appointmentMarkerMovedToGeneric => 'Moved to a new time';

  @override
  String get specialtyFieldLabel => 'Specialties';

  @override
  String get specialtyFieldHelper =>
      'Choose at least one. Add every specialty you practise — the first one you pick is shown to patients first.';

  @override
  String get specialtySearchLabel => 'Search specialties';

  @override
  String get specialtySearchHint => 'e.g. child specialist, ENT, skin';

  @override
  String specialtyAlsoCalled(String alias) {
    return 'also called $alias';
  }

  @override
  String get specialtyNotBookable => 'Not bookable';

  @override
  String specialtyNoMatch(String query) {
    return 'No specialty matches “$query”.';
  }

  @override
  String specialtyMoreResults(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more matches — keep typing to narrow them',
      one: '1 more match — keep typing to narrow it',
    );
    return '$_temp0';
  }

  @override
  String get specialtyPrimaryLabel => 'Primary specialty';

  @override
  String get specialtyMakePrimary => 'Make this the primary specialty';

  @override
  String specialtyPrimaryChip(String specialty) {
    return '$specialty (primary)';
  }

  @override
  String specialtyRemove(String specialty) {
    return 'Remove $specialty';
  }

  @override
  String get specialtyCatalogError =>
      'Couldn’t load the specialty list. Check your connection and tap Retry.';

  @override
  String get specialtyRetry => 'Retry';

  @override
  String get specialtyRequired => 'Choose at least one specialty.';

  @override
  String get adminRequestedSpecialties => 'Specialties requested';

  @override
  String get adminRequestedSpecialtiesNote =>
      'Declared by the applicant at sign-up — confirm or change before approving.';

  @override
  String get adminRecordedSpecialties => 'Specialties on record';

  @override
  String get adminSpecialtiesSaved => 'Specialties saved.';

  @override
  String get adminSpecialtiesFailed =>
      'Approved, but the specialties couldn’t be saved. Open this user again to retry.';

  @override
  String get navAppointments => 'Visits';

  @override
  String get appointmentsTitle => 'Appointments';

  @override
  String get appointmentsFilterUpcoming => 'Upcoming';

  @override
  String get appointmentsFilterPast => 'Past';

  @override
  String get appointmentsFilterCancelled => 'Cancelled';

  @override
  String get appointmentsHappeningNow => 'Happening now';

  @override
  String get appointmentsHappeningNowOpen => 'Open';

  @override
  String get appointmentsBookCta => 'Book appointment';

  @override
  String get appointmentsEmptyUpcomingTitle => 'No upcoming appointments';

  @override
  String get appointmentsEmptyUpcomingBody =>
      'Book one with a doctor, clinic or specialty — it takes a minute.';

  @override
  String get appointmentsEmptyPast => 'No past appointments yet.';

  @override
  String get appointmentsEmptyCancelled => 'No cancelled appointments.';

  @override
  String get appointmentsErrorTitle => 'Couldn’t load your appointments';

  @override
  String get appointmentsErrorBody => 'Check your connection and tap Retry.';

  @override
  String get appointmentsOfflineBanner =>
      'You’re offline — you can see your saved appointments, but booking and cancelling need a connection.';

  @override
  String get scheduleOfflineBanner =>
      'You’re offline — you can see today’s schedule, but changes need a connection.';

  @override
  String get appointmentsRefreshFailed =>
      'Couldn’t load your appointments. Showing the last-loaded list.';

  @override
  String get appointmentsRetry => 'Retry';

  @override
  String get appointmentsBookAgain => 'Book again';

  @override
  String get appointmentsWaitlistNoTime => 'Waitlisted — no time yet';

  @override
  String appointmentsWaitlistFor(String date) {
    return 'For $date';
  }

  @override
  String get appointmentsNoTimeGroup => 'No time yet';

  @override
  String get appointmentsBookedByStaff => 'Booked by clinic staff';

  @override
  String get appointmentsBookedByPatient => 'Booked by the patient';

  @override
  String appointmentsRowSemantic(String when, String status) {
    return 'Appointment, $when, $status';
  }

  @override
  String appointmentDateTime(String date, String time) {
    return '$date · $time';
  }

  @override
  String appointmentTimeRange(String start, String end) {
    return '$start–$end';
  }

  @override
  String appointmentTimeRangeCrossing(String start, String end) {
    return '$start – $end';
  }

  @override
  String appointmentTimeWithZone(String time, String zone) {
    return '$time $zone';
  }

  @override
  String appointmentDayHeaderToday(String date) {
    return 'Today · $date';
  }

  @override
  String appointmentDayHeaderTomorrow(String date) {
    return 'Tomorrow · $date';
  }

  @override
  String appointmentCrossZoneNote(String zone) {
    return 'Shown in the clinic’s time ($zone). Your phone is on a different time zone.';
  }

  @override
  String get appointmentPurposeLabel => 'Purpose';

  @override
  String get appointmentPatientLabel => 'Patient';

  @override
  String get scheduleRowShowActions => 'Show actions';

  @override
  String get scheduleRowHideActions => 'Hide actions';

  @override
  String get scheduleRowViewDetails => 'View details';

  @override
  String scheduleRowPatient(String name, String time) {
    return '$name, $time';
  }

  @override
  String get appointmentsBookPlaceholder =>
      'Booking isn’t built yet — it arrives with the rest of this release. You can still see and manage the appointments you already have.';

  @override
  String get appointmentDetailTitleFallback => 'Appointment';

  @override
  String get appointmentDetailReschedule => 'Reschedule';

  @override
  String get appointmentDetailCancel => 'Cancel appointment';

  @override
  String get appointmentDetailErrorTitle => 'Couldn’t open this appointment';

  @override
  String get appointmentDetailErrorBody =>
      'Check your connection and tap Retry.';

  @override
  String get appointmentCancelConfirmTitle => 'Cancel this appointment?';

  @override
  String appointmentCancelConfirmBody(String when) {
    return '$when will be cancelled and the time goes back to other patients. You can book again any time.';
  }

  @override
  String get appointmentCancelConfirmConfirm => 'Cancel appointment';

  @override
  String get appointmentCancelConfirmDismiss => 'Keep it';

  @override
  String get appointmentCancelSuccess =>
      'Appointment cancelled. The time is available to other patients again.';

  @override
  String get appointmentCancelNotCancellable =>
      'This appointment can no longer be cancelled — it has already moved on. Pull down to refresh.';

  @override
  String get appointmentCancelFailed =>
      'Couldn’t cancel this appointment. Nothing was changed — check your connection and try again.';

  @override
  String get appointmentRescheduleConfirmTitle => 'Move this appointment?';

  @override
  String get appointmentRescheduleConfirmBody =>
      'We’ll hold your current time until the new one is confirmed. Nothing is lost — the old appointment stays in your history, linked to the new one.';

  @override
  String get appointmentRescheduleConfirmConfirm => 'Pick a new time';

  @override
  String get appointmentRescheduleConfirmDismiss => 'Keep this time';

  @override
  String get debugAppointmentsSection => 'Appointments (Phase 7) screens';

  @override
  String get debugScreenAppointmentsTab =>
      'Appointments tab — populated (sign in as the dev patient)';

  @override
  String get debugScreenAppointmentsTabEmpty =>
      'Appointments tab — EMPTY (run the execute_sql move first)';

  @override
  String get debugScreenAppointmentDetailUpcoming =>
      'Appointment detail — upcoming (Reschedule + Cancel live)';

  @override
  String get debugScreenAppointmentDetailCancelled =>
      'Appointment detail — cancelled (Moved to + Book again)';

  @override
  String get debugScreenAppointmentDetailMoved =>
      'Appointment detail — the replacement (Moved from)';

  @override
  String get debugScreenAppointmentDetailWaitlist =>
      'Appointment detail — waitlisted (no time yet)';

  @override
  String get debugScreenAppointmentBook =>
      'Booking flow — specialty-first discovery';

  @override
  String get appointmentDayToday => 'Today';

  @override
  String get appointmentDayTomorrow => 'Tomorrow';

  @override
  String get bookAppointmentTitle => 'Book appointment';

  @override
  String get bookRescheduleTitle => 'Move appointment';

  @override
  String get bookDiscoveryHeader => 'How would you like to find a doctor?';

  @override
  String get bookModeSpecialty => 'By specialty';

  @override
  String get bookModeProvider => 'By doctor';

  @override
  String get bookModeFacility => 'By clinic';

  @override
  String get bookSearchLabelSpecialty => 'Search a specialty';

  @override
  String get bookSearchHintSpecialty => 'e.g. child specialist, ENT, skin';

  @override
  String get bookSearchLabelProvider => 'Search a doctor by name';

  @override
  String get bookSearchHintProvider => 'At least 3 letters';

  @override
  String get bookSearchLabelFacility => 'Search a clinic';

  @override
  String get bookSearchHintFacility => 'Leave empty to see them all';

  @override
  String bookAliasSubline(String alias) {
    return 'also called $alias';
  }

  @override
  String bookDoctorCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count doctors taking appointments',
      one: '1 doctor taking appointments',
      zero: 'No doctors taking appointments',
    );
    return '$_temp0';
  }

  @override
  String get appointmentsRemindersOffTitle => 'Reminders are off';

  @override
  String get appointmentsRemindersOffBody =>
      'Turn them on so you get a reminder before each appointment.';

  @override
  String bookProviderClinicCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count clinics',
    );
    return '$_temp0';
  }

  @override
  String get bookProviderNoOpenTimes => 'No open times';

  @override
  String get bookProviderTakingAppointments => 'Taking appointments';

  @override
  String get bookDiscoveryEmptyTitle => 'Nothing to show yet';

  @override
  String get bookDiscoveryEmptyBody =>
      'No specialties, doctors or clinics are open for booking right now.';

  @override
  String bookNoMatchSpecialty(String query) {
    return 'No specialty matches “$query”. Try a doctor or clinic name instead.';
  }

  @override
  String bookNoMatchProvider(String query) {
    return 'No doctor matches “$query”. Try a specialty or a clinic instead.';
  }

  @override
  String bookNoMatchFacility(String query) {
    return 'No clinic matches “$query”. Try a specialty or a doctor instead.';
  }

  @override
  String get bookSearchDoctorsCta => 'Search doctors';

  @override
  String bookSpecialtyNoDoctors(String specialty) {
    return 'No doctors are taking appointments in $specialty yet.';
  }

  @override
  String get bookSpecialtyNoDoctorsBody => 'Try another specialty.';

  @override
  String bookFacilityNoDoctors(String facility) {
    return 'No doctors are taking appointments at $facility yet.';
  }

  @override
  String get bookDiscoveryErrorTitle => 'Couldn’t load these results';

  @override
  String get bookDiscoveryErrorBody => 'Check your connection and tap Retry.';

  @override
  String get bookSearchRateLimited =>
      'You’ve searched a lot in the last hour. Wait a few minutes and try again.';

  @override
  String get bookSearchTooShort =>
      'Type at least 3 letters of the doctor’s name.';

  @override
  String bookingForLabel(String name) {
    return 'Booking for: $name';
  }

  @override
  String get bookingForYou => 'You';

  @override
  String get bookingForStatic => 'Booking for you';

  @override
  String bookingForOption(String name, String relationship) {
    return '$name ($relationship)';
  }

  @override
  String bookingForUnnamedDependent(String relationship) {
    return 'Family member ($relationship)';
  }

  @override
  String get bookingForSheetTitle => 'Who is this appointment for?';

  @override
  String get bookingForError =>
      'Couldn’t load your family members. Tap to retry.';

  @override
  String get bookingForMissingSelf =>
      'We couldn’t find your patient record, so booking for yourself isn’t available on this account.';

  @override
  String get bookPickTimeTitle => 'Pick a time';

  @override
  String bookDateAvailableSemantic(String date) {
    return '$date, times available';
  }

  @override
  String bookDateNoneSemantic(String date) {
    return '$date, no times';
  }

  @override
  String bookDateTodaySemantic(String date) {
    return '$date, today';
  }

  @override
  String get bookPartMorning => 'Morning';

  @override
  String get bookPartAfternoon => 'Afternoon';

  @override
  String get bookPartEvening => 'Evening';

  @override
  String get bookTimesHonesty =>
      'Times can be taken by someone else while you’re choosing.';

  @override
  String bookDayClosed(String date) {
    return '$date — the clinic is closed.';
  }

  @override
  String get bookDayClosedBody => 'Pick another day from the strip above.';

  @override
  String bookStripClosedNotice(String date, String reason) {
    return 'Closed $date — $reason';
  }

  @override
  String bookDayClosedReason(String reason) {
    return '$reason — pick another day from the strip above.';
  }

  @override
  String bookDayFull(String date) {
    return 'No free times on $date.';
  }

  @override
  String bookDayFullNext(String when) {
    return 'The next opening is $when';
  }

  @override
  String get bookHorizonEmpty =>
      'This doctor has no open times in the next 14 days.';

  @override
  String get bookHorizonEmptyBody =>
      'Try another doctor or clinic, or check back later.';

  @override
  String get bookTimesErrorTitle => 'Couldn’t load available times';

  @override
  String get bookTimesErrorBody => 'Check your connection and tap Retry.';

  @override
  String get bookConfirmTitle => 'Book this appointment?';

  @override
  String bookConfirmFor(String name) {
    return 'For: $name';
  }

  @override
  String get bookConfirmCta => 'Confirm booking';

  @override
  String get bookConfirmAnyway => 'Book anyway';

  @override
  String get bookConfirmDismiss => 'Pick another time';

  @override
  String get bookRescheduleCta => 'Move to this time';

  @override
  String bookSuccess(String date, String time) {
    return 'Appointment booked — $date at $time. We’ll remind you 24 hours and 3 hours before.';
  }

  @override
  String get bookFailed =>
      'Couldn’t book that time right now. Nothing was booked — check your connection and try again.';

  @override
  String get bookRefusedDayClosed =>
      'The clinic isn’t open then any more. Pick another time.';

  @override
  String get bookRefusedOffTemplate =>
      'That time is no longer on the doctor’s published hours. Pick another time.';

  @override
  String get bookRefusedInThePast =>
      'That time has already passed. Pick a later one.';

  @override
  String get bookRefusedNotAuthorized =>
      'You can’t book for this person. Pick someone else under “Booking for”.';

  @override
  String get bookOverlapPill => 'Overlaps';

  @override
  String get bookOverlapTitle => 'You already have an appointment at this time';

  @override
  String bookOverlapBody(String when) {
    return '$when is already booked for you. That’s fine if you’re bringing someone else — otherwise pick another time.';
  }

  @override
  String bookOverlapBodyMultiple(int count) {
    return 'You already have $count appointments at this time. That’s fine if you’re bringing someone else — otherwise pick another time.';
  }

  @override
  String get bookOverlapCheckFailed =>
      'We couldn’t check your other appointments.';

  @override
  String get bookSlotTakenTitle => 'That time was just taken';

  @override
  String bookSlotTakenBody(String time) {
    return 'Someone booked $time a moment before you. Here are the next free times:';
  }

  @override
  String bookSlotTakenDayFull(String time, String date) {
    return 'Someone booked $time a moment before you, and $date is now full.';
  }

  @override
  String bookSlotTakenNothingLeft(String time) {
    return 'Someone booked $time a moment before you, and there are no other open times we can offer right now.';
  }

  @override
  String bookSlotTakenAlternative(String day, String range) {
    return '$day · $range';
  }

  @override
  String get bookSlotTakenSeeAll => 'See all times';

  @override
  String get bookSlotTakenOriginalSafe =>
      'Your original appointment is still booked.';

  @override
  String bookRescheduleSuccess(String when) {
    return 'Moved to $when. Your old appointment is cancelled and linked in your history.';
  }

  @override
  String get bookRescheduleNotReschedulable =>
      'This appointment can no longer be moved — it has already moved on. Go back and refresh.';

  @override
  String get bookRescheduleFailed =>
      'Couldn’t move this appointment. Nothing was changed — check your connection and try again.';

  @override
  String bookProviderHeaderLine(String name, String detail) {
    return '$name · $detail';
  }

  @override
  String get bookPickClinicTitle => 'Which clinic?';

  @override
  String get appointmentUnknownProvider => 'Doctor not named';

  @override
  String get debugScreenAppointmentBookTimes =>
      'Booking flow — free times (dev doctor, next weekday)';

  @override
  String get debugScreenAppointmentBookOverlap =>
      'Booking flow — SELF-OVERLAP (tap 12:00 next weekday)';

  @override
  String get debugScreenAppointmentBookRecovery =>
      'Booking flow — SLOT-TAKEN recovery (needs a competing insert)';

  @override
  String get debugScreenAppointmentBookDependent =>
      'Booking flow — BOOKING FOR a dependent';

  @override
  String get debugScreenAppointmentBookClosed =>
      'Booking flow — day CLOSED by an override';

  @override
  String get navSchedule => 'Schedule';

  @override
  String get scheduleTitle => 'Schedule';

  @override
  String get scheduleViewDay => 'Day';

  @override
  String get scheduleViewWeek => 'Week';

  @override
  String get scheduleToday => 'Today';

  @override
  String get schedulePreviousDay => 'Previous day';

  @override
  String get scheduleNextDay => 'Next day';

  @override
  String get scheduleChangeDoctor => 'Change doctor';

  @override
  String get scheduleStatBooked => 'Booked';

  @override
  String get scheduleStatArrived => 'Arrived';

  @override
  String get scheduleStatFree => 'Free';

  @override
  String get scheduleArrivedWaiting => 'Arrived, waiting';

  @override
  String scheduleFreeWindow(String range) {
    return '$range free';
  }

  @override
  String get scheduleAdvisoryNote =>
      'Free times can be taken by a patient while you\'re looking.';

  @override
  String scheduleEmptyNoAppointmentsTitle(String day) {
    return 'No appointments on $day';
  }

  @override
  String get scheduleEmptyNoAppointmentsBody =>
      'Booked times show here as patients take them.';

  @override
  String scheduleEmptyNoHoursTitle(String day) {
    return 'No hours are published for $day';
  }

  @override
  String get scheduleEmptyNoHoursBody =>
      'Patients can\'t book this day until weekly hours cover it.';

  @override
  String scheduleEmptyClosedTitle(String day) {
    return '$day — closed';
  }

  @override
  String get scheduleEmptyClosedBody =>
      'You closed this date. Patients can\'t book it.';

  @override
  String scheduleEmptyClosedBodyWithReason(String reason) {
    return '$reason · Patients can\'t book this date.';
  }

  @override
  String get scheduleRowsOutsideHoursNotice =>
      'These appointments sit outside the hours published for this day. They are not cancelled.';

  @override
  String get scheduleRowsOnClosedDayNotice =>
      'You closed this date, so no one can book it. These appointments were booked before that and still stand.';

  @override
  String get scheduleFreeWindowsUnavailable =>
      'Couldn\'t load the free times for this day. The appointments below are up to date.';

  @override
  String get scheduleErrorTitle => 'Couldn\'t load the schedule';

  @override
  String get scheduleErrorBody =>
      'Check your connection and tap Retry. Nothing has changed.';

  @override
  String get scheduleReconnecting => 'Reconnecting…';

  @override
  String scheduleChanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count schedule changes',
      one: '1 schedule change',
    );
    return '$_temp0';
  }

  @override
  String scheduleLastUpdated(String time) {
    return 'Last updated $time';
  }

  @override
  String scheduleWeekRowSummary(int booked, int arrived, int free) {
    return '$booked booked · $arrived arrived · $free free';
  }

  @override
  String get scheduleWeekRowNoHours => 'No hours published';

  @override
  String get scheduleWeekRowClosed => 'Closed';

  @override
  String get schedulePickPractitionerTitle => 'Whose schedule?';

  @override
  String get schedulePickPractitionerBody =>
      'Pick a doctor at this clinic to see their day.';

  @override
  String get scheduleNoFacilityTitle => 'No clinic is linked to your account';

  @override
  String get scheduleNoFacilityBody =>
      'Ask an admin to add you to a facility. This tab shows its schedule once they do.';

  @override
  String get scheduleNoPractitionersTitle =>
      'No doctors publish hours here yet';

  @override
  String get scheduleNoPractitionersBody =>
      'A doctor\'s day appears here once they publish their weekly hours.';

  @override
  String get appointmentActionMarkArrived => 'Mark arrived';

  @override
  String get appointmentActionStartEncounter => 'Start encounter';

  @override
  String get appointmentActionMarkNoShow => 'Mark no-show';

  @override
  String appointmentArriveSuccess(String name) {
    return '$name marked arrived.';
  }

  @override
  String get appointmentArriveSuccessGeneric => 'Marked arrived.';

  @override
  String get appointmentArriveNotArrivable =>
      'This appointment has already moved on — nothing changed. Pull down to refresh.';

  @override
  String appointmentEncounterResuming(String name) {
    return 'Resuming $name\'s open visit.';
  }

  @override
  String get appointmentEncounterResumingGeneric => 'Resuming the open visit.';

  @override
  String appointmentEncounterStarted(String name) {
    return 'Encounter started for $name.';
  }

  @override
  String get appointmentEncounterStartedGeneric => 'Encounter started.';

  @override
  String get appointmentLifecycleFailed =>
      'Couldn\'t update this appointment. Nothing changed — check your connection and try again.';

  @override
  String get appointmentNoShowConfirmTitle => 'Mark as no-show?';

  @override
  String appointmentNoShowConfirmBody(String when) {
    return '$when will be recorded as not attended. It goes on the patient\'s appointment history — ask an admin if it needs correcting.';
  }

  @override
  String get appointmentNoShowFreedWindowNote =>
      'The time stops being held — if it hasn\'t passed, other patients can book it again. Nobody is offered it automatically.';

  @override
  String get appointmentNoShowConfirmConfirm => 'Mark no-show';

  @override
  String get appointmentNoShowConfirmDismiss => 'Not yet';

  @override
  String get appointmentNoShowSuccess => 'Recorded as a no-show.';

  @override
  String get appointmentNoShowNotNoshowable =>
      'This appointment has already moved on — nothing changed. Pull down to refresh.';

  @override
  String get worklistSectionTodayAppointments => 'Today\'s appointments';

  @override
  String get worklistTodayAppointmentsEmpty => 'No appointments today.';

  @override
  String get worklistSeeAllSchedule => 'See all';

  @override
  String get worklistTodayAppointmentsLoading =>
      'Loading today\'s appointments…';

  @override
  String get debugScreenScheduleToday =>
      'Provider schedule — TODAY (live, arrived strip)';

  @override
  String get debugScreenScheduleWeek =>
      'Provider schedule — WEEK toggle (7 day summaries)';

  @override
  String get debugScreenScheduleOverrideDay =>
      'Provider schedule — OVERRIDE day (Hours changed chip)';

  @override
  String get debugScreenScheduleNurse =>
      'Provider schedule — NURSE (pick whose schedule)';

  @override
  String get debugScreenClinicianAppointmentArrived =>
      'Appointment detail — CLINICIAN rail (arrived)';

  @override
  String get reminderNotificationTitle => 'Appointment reminder';

  @override
  String reminderNotificationBodyTomorrow(String time) {
    return 'You have an appointment tomorrow at $time.';
  }

  @override
  String reminderNotificationBodyToday(String time) {
    return 'You have an appointment at $time today.';
  }

  @override
  String reminderNotificationBodyOnDay(String day, String time) {
    return 'You have an appointment on $day at $time.';
  }

  @override
  String reminderNotificationBodyInHours(int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      hours,
      locale: localeName,
      other: 'You have an appointment in $hours hours.',
      one: 'You have an appointment in 1 hour.',
    );
    return '$_temp0';
  }

  @override
  String reminderNotificationBodyInMinutes(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: 'You have an appointment in $minutes minutes.',
      one: 'You have an appointment in 1 minute.',
    );
    return '$_temp0';
  }

  @override
  String get reminderChannelName => 'Appointment reminders';

  @override
  String get reminderChannelDescription =>
      'Reminders for your upcoming appointments';

  @override
  String get reminderPrefsTitle => 'Appointment reminders';

  @override
  String get settingsRemindersSubtitle =>
      'When to be reminded before an appointment';

  @override
  String get reminderPrefsIntro =>
      'Choose when you\'d like to be reminded before an appointment.';

  @override
  String get reminderPrefsLeadsHeading => 'Remind me';

  @override
  String get reminderPrefsLeadWeek => '1 week before';

  @override
  String get reminderPrefsLeadTwoDays => '2 days before';

  @override
  String get reminderPrefsLeadDay => '24 hours before';

  @override
  String get reminderPrefsLeadThreeHours => '3 hours before';

  @override
  String get reminderPrefsLeadHour => '1 hour before';

  @override
  String reminderPrefsLeadCustom(int minutes) {
    return '$minutes minutes before';
  }

  @override
  String get reminderPrefsAllOff =>
      'Reminders off — you\'ll still see appointments in the app.';

  @override
  String get reminderPrefsOnThisPhoneNote =>
      'Reminders are scheduled on this phone. If you sign in on another device, set them there too.';

  @override
  String get reminderPrefsSaving => 'Saved. Syncing…';

  @override
  String get reminderPrefsSaved => 'Reminder settings saved.';

  @override
  String get reminderPrefsSaveFailed =>
      'Couldn\'t save your reminder settings. Tap Retry.';

  @override
  String get reminderPrefsLoadFailed =>
      'Couldn\'t load your reminder settings.';

  @override
  String get reminderPrefsRetry => 'Retry';

  @override
  String get reminderPrefsInvalidLeads =>
      'Those reminder times weren\'t accepted. Nothing was changed.';

  @override
  String get reminderPermissionNotRequestedTitle => 'Turn on notifications';

  @override
  String get reminderPermissionNotRequestedBody =>
      'Reminders need permission to show notifications on this phone.';

  @override
  String get reminderPermissionNotRequestedAction => 'Allow notifications';

  @override
  String get reminderPermissionBlockedTitle => 'Notifications are blocked';

  @override
  String get reminderPermissionBlockedBody =>
      'No reminder can reach you until you turn notifications back on: Settings › Apps › Wumi Health › Notifications. Your appointments are still in the app.';

  @override
  String get reminderPermissionExactRefusedTitle =>
      'Reminders may arrive a few minutes late';

  @override
  String get reminderPermissionExactRefusedBody =>
      'Reminders will arrive within a few minutes of the time you picked. Allow exact alarms for the exact minute.';

  @override
  String get reminderPermissionExactRefusedAction => 'Allow exact alarms';

  @override
  String get reminderPermissionGrantedTitle => 'Reminders are on';

  @override
  String get reminderPermissionGrantedBody =>
      'You\'ll be reminded at the times shown above.';

  @override
  String get reminderPermissionUnsupportedTitle =>
      'Reminders aren\'t available on this device';

  @override
  String get reminderPermissionUnsupportedBody =>
      'You\'ll still see your appointments in the app.';

  @override
  String get debugScreenReminderPreferences =>
      'Reminder preferences (defaults 24h + 3h)';

  @override
  String get debugScreenReminderPermissionLadder =>
      'Reminder preferences — PERMISSION LADDER states';

  @override
  String get availabilityTitle => 'Manage availability';

  @override
  String availabilityTitleFor(String name) {
    return 'Manage availability · $name';
  }

  @override
  String get availabilitySaveCta => 'Save availability';

  @override
  String get availabilitySaved =>
      'Availability saved. Patients can book these times now.';

  @override
  String get availabilityRetry => 'Retry';

  @override
  String get availabilityLoadErrorTitle => 'Couldn\'t load your availability';

  @override
  String get availabilityLoadErrorBody =>
      'Check your connection and tap Retry.';

  @override
  String get availabilitySaveErrorBody =>
      'Couldn\'t save your availability. Your changes are kept — check your connection and try again.';

  @override
  String get availabilityNoTargetTitle => 'No calendar selected';

  @override
  String get availabilityNoTargetBody =>
      'Pick a doctor on the Schedule tab first, then come back here.';

  @override
  String get availabilityWeeklyTitle => 'Weekly hours';

  @override
  String get availabilityNoHoursBody =>
      'You haven\'t published any hours yet. Set your weekly hours so patients can book.';

  @override
  String get availabilityClosed => 'Closed';

  @override
  String get availabilityFieldStart => 'Start';

  @override
  String get availabilityFieldEnd => 'End';

  @override
  String get availabilityFieldSlot => 'Slot length';

  @override
  String availabilitySlotMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String get availabilitySlotShorter => 'Shorter slots';

  @override
  String get availabilitySlotLonger => 'Longer slots';

  @override
  String get availabilityInvalidWindow =>
      'The end time has to be after the start time.';

  @override
  String availabilityExtraSessions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'This day has $count more sessions. Editing here changes the first one only.',
      one:
          'This day has 1 more session. Editing here changes the first one only.',
    );
    return '$_temp0';
  }

  @override
  String get availabilityCopyMonday => 'Copy Monday to all weekdays';

  @override
  String availabilityClosedWithBookingsTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count appointments are already booked in the hours you just closed.',
      one: '1 appointment is already booked in the hours you just closed.',
    );
    return '$_temp0';
  }

  @override
  String get availabilityClosedWithBookingsBody =>
      'They are not cancelled — you\'ll see them flagged on your schedule. Closing the hours only stops new bookings.';

  @override
  String get availabilityClosedWithBookingsPill => 'Already booked';

  @override
  String get availabilityReviewBookings => 'Review them';

  @override
  String get availabilityOverridesTitle => 'Specific days & holidays';

  @override
  String get availabilityOverridePrecedence =>
      'A date change always wins over your weekly hours.';

  @override
  String get availabilityNoOverrides => 'No date changes.';

  @override
  String get availabilityAddDateChange => 'Add a date change';

  @override
  String get availabilityOverrideClosed => 'Closed';

  @override
  String get availabilityOverrideDifferentHours => 'Different hours';

  @override
  String get availabilityOverrideCustom => 'Different hours';

  @override
  String availabilityOverrideHours(String start, String end) {
    return '$start – $end';
  }

  @override
  String availabilityOverridePast(String date) {
    return '$date (past)';
  }

  @override
  String get availabilityOverrideRemove => 'Remove this date change';

  @override
  String availabilityOverrideSheetTitle(String date) {
    return '$date';
  }

  @override
  String get availabilityOverrideReasonLabel => 'Reason (optional)';

  @override
  String get availabilityOverrideSaveCta => 'Save this date change';

  @override
  String get availabilityOverrideDismiss => 'Leave it as it is';

  @override
  String availabilityCloseDayTitle(String date) {
    return 'Close $date?';
  }

  @override
  String availabilityCloseDayBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count appointments are already booked that day. Closing it stops new bookings — it does not cancel the existing ones.',
      one:
          '1 appointment is already booked that day. Closing it stops new bookings — it does not cancel the existing one.',
    );
    return '$_temp0';
  }

  @override
  String get availabilityCloseDayConfirm => 'Close the day';

  @override
  String get availabilityCloseDayDismiss => 'Leave it open';

  @override
  String get availabilityOverrideSaved => 'Date change saved.';

  @override
  String get availabilityOverrideCleared =>
      'Date change removed. Your weekly hours apply again.';

  @override
  String get availabilityDelegatesTitle => 'Who can edit my times';

  @override
  String get availabilityNoDelegates => 'No one else can edit your times.';

  @override
  String get availabilityAddDelegate => 'Add someone';

  @override
  String get availabilityAddDelegateTitle =>
      'Who should be able to edit these times?';

  @override
  String get availabilityAddDelegateSearchLabel => 'Search staff by name';

  @override
  String get availabilityAddDelegateSearchHelper =>
      'Doctors, nurses, pharmacists and lab staff';

  @override
  String get availabilityAddDelegateHint =>
      'Type at least 3 letters of a name.';

  @override
  String availabilityAddDelegateNoMatch(String query) {
    return 'No staff member matches \"$query\".';
  }

  @override
  String get availabilityAddDelegateSearchError =>
      'Couldn\'t search staff right now. Try again in a moment.';

  @override
  String availabilityDelegateAddedOn(String date) {
    return 'added $date';
  }

  @override
  String get availabilityDelegateUnnamed => 'Staff member';

  @override
  String availabilityDelegateAdded(String name) {
    return '$name can now edit your times.';
  }

  @override
  String availabilityDelegateRemoved(String name) {
    return '$name can no longer edit your times.';
  }

  @override
  String get availabilityDelegateReadOnly =>
      'Only the doctor or a clinic admin can change this list.';

  @override
  String availabilityRemoveDelegateTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String get availabilityRemoveDelegateBody =>
      'They will no longer be able to change your availability. Appointments they already booked are not affected.';

  @override
  String get availabilityRemoveDelegateConfirm => 'Remove';

  @override
  String get availabilityRemoveDelegateDismiss => 'Keep access';

  @override
  String availabilityDeniedBody(String name) {
    return 'You can\'t edit $name\'s times. Ask them to add you.';
  }

  @override
  String get availabilityDeniedBodyGeneric =>
      'You can\'t edit these times. Ask the doctor to add you.';

  @override
  String get weekdayMonday => 'Monday';

  @override
  String get weekdayTuesday => 'Tuesday';

  @override
  String get weekdayWednesday => 'Wednesday';

  @override
  String get weekdayThursday => 'Thursday';

  @override
  String get weekdayFriday => 'Friday';

  @override
  String get weekdaySaturday => 'Saturday';

  @override
  String get weekdaySunday => 'Sunday';

  @override
  String get debugScreenManageAvailabilitySelf =>
      'Manage availability — SELF (hours + override + delegate)';

  @override
  String get debugScreenManageAvailabilityDelegate =>
      'Manage availability — AS A DELEGATE (the qualified title)';

  @override
  String get debugScreenManageAvailabilityDenied =>
      'Manage availability — PERMISSION DENIED (read-only)';

  @override
  String get debugScreenStaffBookingOverbook =>
      'Staff booking — FORCE-OVERBOOK reason picker';

  @override
  String get staffBookTitle => 'Book for a patient';

  @override
  String get staffBookPatientHeader => 'Which patient?';

  @override
  String get staffBookScanCta => 'Scan health card';

  @override
  String get staffBookRegisterCta => 'Register a new patient';

  @override
  String get staffBookPatientNotFound => 'No patient matches that CNIC.';

  @override
  String get staffBookLookupErrorTitle => 'Couldn\'t look up that patient';

  @override
  String get staffBookPatientUnnamed => 'This patient';

  @override
  String get staffBookUsePatientCta => 'Book for this patient';

  @override
  String get staffBookPractitionerHeader => 'Whose calendar?';

  @override
  String get staffBookNoPractitioners =>
      'No doctors are taking appointments here yet.';

  @override
  String get staffBookNoPractitionersBody =>
      'Publish weekly hours from Manage availability first.';

  @override
  String get staffBookTakenHeader => 'Already booked';

  @override
  String get staffBookTakenMarker => 'Booked';

  @override
  String get staffBookOutsideCta => 'Book outside open times';

  @override
  String get staffBookZoneUnknown =>
      'Open a day with published hours first — we need the clinic\'s time zone to place the appointment.';

  @override
  String get staffBookOverbookSuccess =>
      'Appointment booked over an existing one. Your reason is on the record.';

  @override
  String get overbookOccupiedTitle => 'This time is already booked';

  @override
  String overbookOccupiedBody(String when) {
    return '$when is taken by another patient. You can still book it — give a reason so it\'s on the record.';
  }

  @override
  String get overbookOccupiedPill => 'Already booked';

  @override
  String get overbookClosedTitle => 'This time is outside open hours';

  @override
  String overbookClosedBody(String when) {
    return '$when isn\'t in this doctor\'s published hours. You can still book it — give a reason so it\'s on the record.';
  }

  @override
  String get overbookClosedPill => 'Outside open times';

  @override
  String get overbookPickerHeader =>
      'Why are you booking over an existing appointment?';

  @override
  String get overbookReasonEmergency => 'Emergency / urgent case';

  @override
  String get overbookReasonTravelledFar => 'Patient travelled from far';

  @override
  String get overbookReasonDoctorApproved => 'Doctor approved this addition';

  @override
  String get overbookReasonSameDayFollowUp => 'Follow-up must be same day';

  @override
  String get overbookReasonClinicRequested => 'Clinic asked to fit them in';

  @override
  String get overbookReasonOther => 'Other (add a note)';

  @override
  String get overbookReasonOtherRecorded => 'Other';

  @override
  String get appointmentOverbookReasonLabel => 'Overbook reason';

  @override
  String get overbookNoteLabel => 'Add a note (optional)';

  @override
  String get overbookAuditNote => 'Recorded in the audit log with your name.';

  @override
  String get overbookGateReason =>
      'Pick a reason first — it\'s recorded with the booking.';

  @override
  String get overbookConfirmCta => 'Book over this time';

  @override
  String get overbookDismiss => 'Pick a free time';

  @override
  String get overbookRefusedStaffOnly =>
      'Only clinic staff can book over an existing appointment.';

  @override
  String get overbookRefusedReasonRequired =>
      'That booking needs a reason. Pick one and try again.';

  @override
  String get scheduleFreeWindowTapHint => 'Opens booking for this time';

  @override
  String get staffFacility => 'Facility';

  @override
  String get staffChooseFacility => 'Choose a facility';

  @override
  String get staffFacilityReadError => 'Facility list unavailable.';

  @override
  String get staffNetworkOpenIncidents => 'Open incidents';

  @override
  String get staffNetworkAccessReviews => 'Emergency access awaiting review';

  @override
  String get staffAuditSummaryUnavailable =>
      'Network audit figures are unavailable.';

  @override
  String get staffAuditEventsUnavailable =>
      'Couldn’t load the emergency access reviews.';

  @override
  String get staffSettlementUnavailable => 'Couldn’t load settlement batches.';

  @override
  String get staffNoAuditEvents =>
      'No emergency access events in the last 30 days.';

  @override
  String get staffAuditReviewError =>
      'Review could not be saved. Your note is still here.';

  @override
  String get staffAuditReviewSaved => 'Review recorded.';

  @override
  String get staffNoMemberships =>
      'No facility memberships are linked to this account.';

  @override
  String get staffMetricUnavailable => 'Unavailable';

  @override
  String get staffReviewAccessTitle => 'Review emergency access';

  @override
  String get staffReviewOutcome => 'Outcome';

  @override
  String get staffReviewNote => 'Audit note (at least 10 characters)';

  @override
  String get staffReviewSubmit => 'Submit review';

  @override
  String get w13FcTitle => 'علاج تلاش کریں';

  @override
  String get w13FcRedFlagsTitle => 'پہلے، حفاظتی جانچ';

  @override
  String get w13FcRedFlagsBody => 'کیا اس وقت ان میں سے کچھ ہو رہا ہے؟';

  @override
  String get w13FcNoneOfThese => 'ان میں سے کچھ نہیں';

  @override
  String get w13FcContinue => 'جاری رکھیں';

  @override
  String get w13FcCategoryTitle => 'آپ کو سب سے زیادہ کیا تکلیف ہے؟';

  @override
  String get w13FcScaleHint =>
      '0 کا مطلب کوئی تکلیف نہیں۔ 10 کا مطلب بدترین تکلیف جس کا آپ تصور کر سکیں۔';

  @override
  String get w13FcResultTitle => 'کس سے معائنہ کروائیں';

  @override
  String get w13FcUrgentToday => 'آج ہی معائنہ کروائیں۔';

  @override
  String get w13FcSoonWeek => 'ایک ہفتے کے اندر معائنہ کروائیں۔';

  @override
  String get w13FcRoutine => 'عام اپائنٹمنٹ لیں۔';

  @override
  String get w13FcSelfCare =>
      'عام طور پر اس کا خیال گھر پر رکھا جا سکتا ہے۔ اگر حالت بگڑے یا بہتر نہ ہو تو ڈاکٹر کو دکھائیں۔';

  @override
  String w13FcFindSpecialist(String specialty) {
    return '$specialty تلاش کریں';
  }

  @override
  String get w13FcFindDoctor => 'ڈاکٹر تلاش کریں';

  @override
  String get w13FcFindDentist => 'ڈینٹسٹ تلاش کریں';

  @override
  String get w13FcDisclaimer =>
      'یہ صرف رہنمائی ہے کہ آپ کہاں جائیں، تشخیص نہیں۔ اگر طبیعت زیادہ خراب ہو تو فوراً مدد لیں۔';

  @override
  String get w13FcBrowse => 'ڈاکٹرز، ڈینٹسٹس اور کلینکس دیکھیں';

  @override
  String get w13FcEmergencyTitle => 'ایمرجنسی';

  @override
  String get w13FcEmergencyHeadline => 'اس کے لیے ابھی فوری مدد چاہیے';

  @override
  String get w13FcEmergencyBody =>
      'ابھی قریبی ایمرجنسی میں جائیں، یا ان میں سے کسی نمبر پر کال کریں۔';

  @override
  String w13FcCall(String label, String number) {
    return '$label کو کال کریں ($number)';
  }

  @override
  String get w13FcEmergencyNoBooking =>
      'اپائنٹمنٹ کا انتظار نہ کریں۔ اگر ممکن ہو تو کسی کو اپنے پاس رہنے کو کہیں۔';

  @override
  String get w13FcResultsTitle => 'ڈاکٹرز اور کلینکس';

  @override
  String get w13FcSearchHint => 'نام، اسپیشلٹی یا سروس';

  @override
  String get w13FcCity => 'شہر یا علاقہ';

  @override
  String get w13FcKindAll => 'سب';

  @override
  String get w13FcKindDoctor => 'ڈاکٹرز';

  @override
  String get w13FcKindDentist => 'ڈینٹسٹس';

  @override
  String get w13FcKindClinic => 'کلینکس';

  @override
  String get w13FcKindHospital => 'ہسپتال';

  @override
  String get w13FcComingSoonTitle => 'جلد آ رہا ہے';

  @override
  String get w13FcComingSoonBody =>
      'عوامی ڈائریکٹری ابھی شروع نہیں ہوئی۔ آپ اب بھی اپائنٹمنٹس سے اپنے کلینک میں وقت لے سکتے ہیں۔';

  @override
  String get w13FcNoResultsTitle => 'کوئی نتیجہ نہیں';

  @override
  String get w13FcNoResultsBody =>
      'کوئی اور نام، قریبی شہر یا کم فلٹر آزمائیں۔';

  @override
  String get w13FcLoadMore => 'مزید دکھائیں';

  @override
  String get w13FcNextToday => 'آج دستیاب';

  @override
  String get w13FcNextTomorrow => 'کل دستیاب';

  @override
  String get w13FcNextWeek => 'اس ہفتے دستیاب';

  @override
  String get w13FcNextLater => 'بعد میں دستیاب';

  @override
  String get w13FcPmdcVerified => 'PMDC سے تصدیق شدہ';

  @override
  String w13FcPmdcNumber(String number) {
    return 'PMDC سے تصدیق شدہ · $number';
  }

  @override
  String get w13FcSoloPractice => 'اپنا کلینک';

  @override
  String w13FcFee(String amount) {
    return 'فیس $amount';
  }

  @override
  String get w13FcProfileTitle => 'پروفائل';

  @override
  String get w13FcQualifications => 'قابلیت';

  @override
  String get w13FcBookTitle => 'اپائنٹمنٹ لیں';

  @override
  String w13FcBookAt(String place) {
    return '$place میں وقت لیں';
  }

  @override
  String get w13FcNotBookable =>
      'اس ڈاکٹر کے لیے آن لائن بکنگ ابھی دستیاب نہیں۔';

  @override
  String get w13FcServices => 'خدمات';

  @override
  String get w13FcDepartments => 'شعبے';

  @override
  String get w13FcDoctorsHere => 'یہاں کے ڈاکٹرز';

  @override
  String get w13HhTitle => 'صحت کی تاریخ';

  @override
  String get w13HhIntro =>
      'ملاقات سے پہلے اپنے کلینک کو اپنی صحت کے بارے میں بتائیں۔ جتنا ہو سکے جواب دیں۔ آپ کوئی بھی سوال چھوڑ سکتے ہیں۔';

  @override
  String w13HhProgress(int done, int total) {
    return '$total میں سے $done حصے مکمل';
  }

  @override
  String get w13HhReportedChip => 'آپ کی بتائی ہوئی معلومات';

  @override
  String get w13HhReportedNote =>
      'جب تک کوئی معالج آپ کے جوابات کی جانچ نہ کرے، ان پر \"آپ کی بتائی ہوئی معلومات\" لکھا رہے گا۔';

  @override
  String get w13HhProxyBanner =>
      'آپ یہ کسی ایسے شخص کے لیے بھر رہے ہیں جس کی آپ دیکھ بھال کرتے ہیں۔';

  @override
  String get w13HhSubmittedBanner =>
      'آپ یہ اپنے کلینک کو بھیج چکے ہیں۔ آپ اب بھی اسے بدل کر دوبارہ بھیج سکتے ہیں۔';

  @override
  String get w13HhShareToggle =>
      'آئندہ جن کلینکس میں جاؤں وہ یہ جوابات دیکھ سکیں';

  @override
  String get w13HhSubmit => 'اپنے کلینک کو بھیجیں';

  @override
  String get w13HhSubmitAgain => 'تازہ جوابات بھیجیں';

  @override
  String get w13HhSubmitted =>
      'بھیج دیا گیا۔ آپ کا کلینک ملاقات سے پہلے اسے دیکھ سکتا ہے۔';

  @override
  String get w13HhAddIdentity => 'اپنی بنیادی معلومات درج کریں';

  @override
  String get w13HhRetry => 'دوبارہ کوشش کریں';

  @override
  String get w13HhSave => 'محفوظ کریں';

  @override
  String get w13HhSaved => 'محفوظ ہو گیا۔';

  @override
  String get w13HhQueued =>
      'اس فون پر محفوظ ہو گیا۔ انٹرنیٹ واپس آنے پر بھیج دیا جائے گا۔';

  @override
  String get w13HhSkip => 'ابھی چھوڑ دیں';

  @override
  String get w13HhDecline => 'بتانا نہیں چاہتے';

  @override
  String get w13HhAddItem => 'شامل کریں';

  @override
  String get w13HhRemoveItem => 'ہٹائیں';

  @override
  String get w13HhDone => 'ہو گیا';

  @override
  String get w13HhEmptyItems => 'ابھی کچھ شامل نہیں کیا گیا۔';

  @override
  String get w13HhLockedTitle => 'آپ کا کلینک پہلے ہی جانچ چکا ہے';

  @override
  String get w13HhLockedNote =>
      'کسی معالج نے ان کی جانچ کر لی ہے، اس لیے آپ انہیں یہاں نہیں بدل سکتے۔ اگر کچھ غلط ہو تو اپنے کلینک کو بتائیں۔';

  @override
  String get w13HhProtected => 'آپ کے والٹ میں محفوظ';

  @override
  String w13HhCheckField(String field) {
    return '\"$field\" دوبارہ دیکھیں۔';
  }

  @override
  String get w13HhPickDate => 'تاریخ منتخب کریں';

  @override
  String get w13HhClear => 'صاف کریں';

  @override
  String get w13LabTitle => 'لیب ٹیسٹ';

  @override
  String get w13LabOrdersTitle => 'ڈاکٹر کے تجویز کردہ ٹیسٹ';

  @override
  String get w13LabNoOrders => 'بُک کرنے کے لیے کوئی ٹیسٹ باقی نہیں۔';

  @override
  String w13LabOrderedBy(String name) {
    return 'تجویز کنندہ: $name';
  }

  @override
  String get w13LabBookingsTitle => 'میری لیب بکنگز';

  @override
  String get w13LabNoBookings => 'آپ کی کوئی لیب بکنگ نہیں۔';

  @override
  String get w13LabBookingOff =>
      'ایپ میں لیب بکنگ ابھی شروع نہیں ہوئی۔ بکنگ کے لیے لیب کو فون کریں۔';

  @override
  String get w13LabSearchTitle => 'لیب تلاش کریں';

  @override
  String get w13LabSearchHint => 'ٹیسٹ یا لیب کا نام';

  @override
  String get w13LabHomeOnly => 'صرف وہ لیبز جو گھر سے نمونہ لیتی ہیں';

  @override
  String get w13LabSearch => 'تلاش کریں';

  @override
  String get w13LabComingSoonBody => 'لیب تلاش ابھی شروع نہیں ہوئی۔';

  @override
  String get w13LabHomeAvailable => 'گھر سے نمونہ';

  @override
  String get w13LabStRequested => 'درخواست بھیج دی، لیب کا انتظار';

  @override
  String get w13LabStConfirmed => 'تصدیق شدہ';

  @override
  String get w13LabStCollected => 'نمونہ لے لیا گیا';

  @override
  String get w13LabStCancelled => 'منسوخ';

  @override
  String get w13LabStNoShow => 'نہیں پہنچے';

  @override
  String get w13LabModeVisit => 'لیب جائیں';

  @override
  String get w13LabModeHome => 'گھر سے نمونہ';

  @override
  String get w13LabPromptCare =>
      'ایک نتیجے پر توجہ کی ضرورت ہے۔ آج ہی اپنے ڈاکٹر سے رابطہ کریں۔';

  @override
  String get w13LabCancel => 'بکنگ منسوخ کریں';

  @override
  String get w13LabProfileTitle => 'لیب';

  @override
  String w13LabHomeArea(String city, String fee) {
    return '$city میں گھر سے نمونہ: $fee';
  }

  @override
  String get w13LabTestsTitle => 'ٹیسٹ';

  @override
  String get w13LabNeedsOrder => 'ڈاکٹر کی ہدایت ضروری';

  @override
  String get w13LabBook => 'بُک کریں';

  @override
  String get w13LabBookTitle => 'لیب ٹیسٹ بُک کریں';

  @override
  String w13LabPreparation(String text) {
    return 'ٹیسٹ سے پہلے: $text';
  }

  @override
  String get w13LabWhen => 'آپ کب جانا چاہیں گے؟';

  @override
  String get w13LabWhenHelp =>
      'اگلے 30 دنوں میں کوئی دن چنیں۔ لیب تصدیق کرے گی یا کوئی اور وقت بتائے گی۔';

  @override
  String get w13LabPickTime => 'وقت منتخب کریں';

  @override
  String get w13LabPastTime => 'ابھی کے بعد کا وقت منتخب کریں۔';

  @override
  String get w13LabAddressLine => 'مکان اور گلی';

  @override
  String get w13LabArea => 'علاقہ';

  @override
  String get w13LabCity => 'شہر';

  @override
  String get w13LabPhone => 'نمونہ لینے والے کے لیے فون نمبر';

  @override
  String get w13LabSendRequest => 'بکنگ کی درخواست بھیجیں';

  @override
  String get w13LabRequestedTitle => 'درخواست بھیج دی گئی';

  @override
  String get w13LabRequestedBody =>
      'لیب آپ کے وقت کی تصدیق کرے گی۔ صورتحال میری لیب بکنگز میں نظر آئے گی۔';

  @override
  String get w13HomeFindCare => 'علاج تلاش کریں';

  @override
  String get w13HomeHealthHistory => 'صحت کی تاریخ';

  @override
  String get w13HomeLabTests => 'لیب ٹیسٹ';

  @override
  String get w13ErrOffline =>
      'آپ آف لائن ہیں۔ اپنا کنکشن چیک کریں اور دوبارہ کوشش کریں۔';

  @override
  String get w13ErrRateLimited =>
      'بہت زیادہ کوششیں ہو گئیں۔ چند منٹ انتظار کریں، پھر دوبارہ کوشش کریں۔';

  @override
  String get w13ErrVersionConflict =>
      'یہ کسی اور ڈیوائس پر بدل گیا ہے۔ ہم نے تازہ ترین ورژن لوڈ کر دیا ہے۔ اسے دیکھیں اور دوبارہ کوشش کریں۔';

  @override
  String get w13ErrInvalidIdentifier =>
      'شناختی کارڈ یا ب فارم کا 13 ہندسوں والا نمبر درج کریں۔';

  @override
  String get w13ErrInvalidPhone => 'موبائل نمبر اس طرح درج کریں: 0300 1234567';

  @override
  String get w13ErrMinimumIdentity =>
      'پہلے اپنا نام، تاریخ پیدائش، جنس اور موبائل نمبر درج کریں۔';

  @override
  String get w13ErrExistingRecord =>
      'کسی کلینک نے یہ شناختی نمبر پہلے ہی رجسٹر کیا ہوا ہے۔ وہ ریکارڈ تلاش کر کے اسے لنک کریں۔';

  @override
  String get w13ErrOtpExpired =>
      'اس کوڈ کی مدت ختم ہو گئی ہے۔ نیا کوڈ منگوائیں یا ریسپشن سے مدد لیں۔';

  @override
  String get w13ErrIllegalTransition =>
      'یہ مرحلہ پہلے ہی مکمل ہو چکا ہے۔ ہم آپ کو اگلے مرحلے پر لے آئے ہیں۔';

  @override
  String get w13ErrInvalidInput =>
      'کچھ جوابات درست کرنے کی ضرورت ہے۔ نشان زدہ خانے دیکھیں اور دوبارہ کوشش کریں۔';

  @override
  String get w13ErrDescriptionRequired =>
      'اسے اپنے الفاظ میں لکھیں، یا فہرست سے منتخب کریں۔';

  @override
  String get w13ErrFeatureOff =>
      'یہ سہولت ابھی شروع نہیں ہوئی۔ براہ کرم بعد میں کوشش کریں۔';

  @override
  String get w13ErrListingNotFound =>
      'یہ صفحہ نہیں ملا۔ ہو سکتا ہے اب یہ فہرست میں نہ ہو۔';

  @override
  String get w13ErrOrderRequired =>
      'اس ٹیسٹ کے لیے ڈاکٹر کی ہدایت ضروری ہے۔ پہلے ڈاکٹر سے وقت لیں۔';

  @override
  String get w13ErrSelfOrderOff =>
      'ڈاکٹر کی ہدایت کے بغیر یہ ٹیسٹ بُک کرنا ابھی دستیاب نہیں۔';

  @override
  String get w13ErrHomeCollectionUnavailable =>
      'یہ لیب آپ کے علاقے میں گھر سے نمونہ نہیں لیتی۔ لیب جانے کا انتخاب کریں۔';

  @override
  String get w13ErrAddressRequired =>
      'گھر سے نمونہ لینے کے لیے اپنا پتہ درج کریں۔';

  @override
  String get w13ErrBookingNotCancellable =>
      'یہ بکنگ اب یہاں سے منسوخ نہیں ہو سکتی۔ لیب کو فون کریں۔';

  @override
  String get w13ErrNotPendingPractitioner =>
      'یہ صرف وہ نیا ڈاکٹر یا ڈینٹسٹ اکاؤنٹ بھیج سکتا ہے جس کی جانچ باقی ہو۔';

  @override
  String get w13ErrSpecialtyRequired => 'کم از کم ایک PMDC اسپیشلٹی شامل کریں۔';

  @override
  String get w13ErrDentalSpecialtyRequired =>
      'ڈینٹل پریکٹس کے لیے کم از کم ایک ڈینٹل اسپیشلٹی ضروری ہے۔';

  @override
  String get w13ErrMedicalSpecialtyRequired =>
      'میڈیکل پریکٹس کے لیے کم از کم ایک میڈیکل اسپیشلٹی ضروری ہے۔';

  @override
  String get w13ErrQualificationEvidence =>
      'ہر اسپیشلٹی کی ڈگری، ادارہ، سال اور سرٹیفکیٹ، اور ساتھ PMDC سرٹیفکیٹ اور ڈگری شامل کریں۔';

  @override
  String get w13ErrRegistrationNumber =>
      'اپنا PMDC نمبر بالکل ویسے ہی درج کریں جیسے چھپا ہے، مثلاً 12345-P';

  @override
  String get w13ErrDuplicateRequest => 'آپ کی ایک درخواست پہلے ہی جانچ میں ہے۔';

  @override
  String get w13ErrFileTooLarge =>
      'یہ فائل بہت بڑی ہے۔ 10 MB سے چھوٹی فائل استعمال کریں۔';

  @override
  String get w13ErrUnsupportedFile =>
      'PDF، JPG، PNG یا WebP فائل استعمال کریں۔';

  @override
  String get w13ErrNotAuthorized =>
      'آپ اس اکاؤنٹ سے یہ نہیں کر سکتے۔ دوبارہ سائن ان کریں یا کلینک سے پوچھیں۔';

  @override
  String get w13ErrGeneric => 'کچھ غلط ہو گیا۔ براہ کرم دوبارہ کوشش کریں۔';

  @override
  String get w13FieldRequired => 'ضروری ہے';

  @override
  String get w13SaveContinue => 'محفوظ کریں اور آگے بڑھیں';

  @override
  String get w13WelcomeAppBar => 'اپنی پروفائل بنائیں';

  @override
  String w13WelcomeStepOf(int n, int total) {
    return 'مرحلہ $n از $total';
  }

  @override
  String get w13WelcomeLoadFailed =>
      'آپ کی پیش رفت لوڈ نہیں ہو سکی۔ واپس جا کر دوبارہ کوشش کریں۔';

  @override
  String get w13WelcomeNotNow => 'ابھی نہیں، مجھے ہوم پیج پر لے جائیں';

  @override
  String get w13WelcomeLinked =>
      'آپ کا کلینک ریکارڈ اب اس اکاؤنٹ سے لنک ہو گیا ہے۔';

  @override
  String get w13WelcomeQuestionTitle => 'کیا آپ پہلے کبھی وومی کلینک گئے ہیں؟';

  @override
  String get w13WelcomeQuestionBody =>
      'اگر کسی کلینک نے آپ کو پہلے ہی رجسٹر کیا ہے تو ہم وہ ریکارڈ اس اکاؤنٹ سے لنک کر سکتے ہیں۔';

  @override
  String get w13WelcomeAnswerYes => 'جی ہاں، گیا ہوں';

  @override
  String get w13WelcomeAnswerYesHint => 'میرا ریکارڈ تلاش کریں';

  @override
  String get w13WelcomeAnswerNotSure => 'مجھے یقین نہیں';

  @override
  String get w13WelcomeAnswerNotSureHint =>
      'دیکھیں کہ کسی کلینک نے مجھے رجسٹر کیا ہے یا نہیں';

  @override
  String get w13WelcomeAnswerNo => 'نہیں، یہ میرا پہلا موقع ہے';

  @override
  String get w13WelcomeAnswerNoHint => 'میری پروفائل بنائیں';

  @override
  String get w13WelcomeFindTitle => 'اپنا کلینک ریکارڈ تلاش کریں';

  @override
  String get w13WelcomeFindNotSureTitle =>
      'آئیں دیکھیں کہ کسی کلینک نے آپ کو رجسٹر کیا ہے یا نہیں';

  @override
  String get w13WelcomeFindBody =>
      'وہ شناختی کارڈ یا ب فارم نمبر درج کریں جو کلینک نے استعمال کیا تھا۔';

  @override
  String get w13WelcomeIdentifierLabel => 'شناختی کارڈ یا ب فارم نمبر';

  @override
  String get w13WelcomeIdentifierHelper => '13 ہندسے، ڈیش کے ساتھ یا بغیر';

  @override
  String get w13WelcomeWhyCnic => 'ہم آپ کا شناختی کارڈ نمبر کیوں پوچھتے ہیں';

  @override
  String get w13WelcomeWhyCnicBody =>
      'کلینک مریضوں کو شناختی کارڈ سے رجسٹر کرتے ہیں۔ ملنے والے ریکارڈ کا صرف کچھ حصہ دکھایا جاتا ہے، اور صرف شناختی نمبر سے ریکارڈ لنک نہیں ہوتا۔ اس کے لیے کلینک کوڈ بھی چاہیے، یا ریسپشن آپ کی شناخت چیک کرے گا۔';

  @override
  String get w13WelcomeFindCta => 'تلاش کریں';

  @override
  String get w13WelcomeConfirmTitle => 'کیا یہ آپ ہیں؟';

  @override
  String get w13WelcomeMaskedInitials => 'نام کے ابتدائی حروف';

  @override
  String get w13WelcomeMaskedBirthYear => 'سال پیدائش';

  @override
  String get w13WelcomeMaskedId => 'شناختی نمبر';

  @override
  String get w13WelcomeNotShown => 'ظاہر نہیں';

  @override
  String get w13WelcomeConfirmBody =>
      'ریکارڈ محفوظ رکھنے کے لیے لنک کرنے سے پہلے ایک اور تصدیق ضروری ہے۔';

  @override
  String get w13WelcomeHaveCode => 'جی ہاں، میرے پاس کلینک کوڈ ہے';

  @override
  String get w13WelcomeHaveCodeHint => 'کلینک کی پرچی پر لکھا 6 ہندسوں کا کوڈ';

  @override
  String get w13WelcomeNoCode => 'جی ہاں، لیکن میرے پاس کوڈ نہیں';

  @override
  String get w13WelcomeNoCodeHint => 'گم ہو گیا یا کبھی ملا ہی نہیں';

  @override
  String get w13WelcomeNotMe => 'نہیں، یہ میں نہیں ہوں';

  @override
  String get w13WelcomeNotMeHint => 'اس کے بجائے اپنی پروفائل بنائیں';

  @override
  String get w13WelcomeCodeTitle => 'اپنا کلینک کوڈ درج کریں';

  @override
  String get w13WelcomeCodeBody =>
      'یہ وہ 6 ہندسوں کا کوڈ ہے جو کلینک کی دی ہوئی پرچی پر ہے۔';

  @override
  String get w13WelcomeCodeLabel => 'کلینک کوڈ';

  @override
  String get w13WelcomeLinkCta => 'میرا ریکارڈ لنک کریں';

  @override
  String get w13WelcomeWrongCode =>
      'یہ کوڈ درست نہیں۔ چیک کر کے دوبارہ کوشش کریں۔ بہت زیادہ کوششوں کے بعد ریسپشن کی مدد درکار ہو گی۔';

  @override
  String get w13WelcomeNoCodeLink => 'میرے پاس کوڈ نہیں ہے';

  @override
  String get w13WelcomeLostTitle => 'کوڈ نہیں؟ پھر بھی ریکارڈ لنک ہو سکتا ہے';

  @override
  String get w13WelcomeLostBody =>
      'منتخب کریں کہ آپ کیسے ثابت کریں گے کہ یہ ریکارڈ آپ کا ہے۔';

  @override
  String get w13WelcomeOtpOption => 'کلینک کے پاس موجود فون پر کوڈ بھیجیں';

  @override
  String get w13WelcomeOtpOptionHint =>
      'صرف اگر کلینک نے آپ کا فون نمبر تصدیق کیا ہو';

  @override
  String get w13WelcomeDeskOption => 'ریسپشن پر میری تصدیق کریں';

  @override
  String get w13WelcomeDeskOptionHint =>
      'اگلی بار اپنا اصل شناختی کارڈ ساتھ لائیں';

  @override
  String get w13WelcomeOtpTitle => 'بھیجا گیا کوڈ درج کریں';

  @override
  String get w13WelcomeOtpBody =>
      'ہم نے کلینک کے پاس موجود فون پر 6 ہندسوں کا کوڈ بھیجا ہے۔ یہ 10 منٹ تک کام کرے گا۔';

  @override
  String get w13WelcomeOtpLabel => 'ایک بار کا کوڈ';

  @override
  String get w13WelcomeDeskTitle => 'ریسپشن آپ کا ریکارڈ لنک کرے گا';

  @override
  String get w13WelcomeDeskLead => 'اپنی اگلی ملاقات پر:';

  @override
  String get w13WelcomeDesk1 =>
      'ریسپشن کو بتائیں کہ آپ اپنا وومی اکاؤنٹ لنک کرنا چاہتے ہیں۔';

  @override
  String get w13WelcomeDesk2 =>
      'اپنا اصل شناختی کارڈ دکھائیں (فوٹو کاپی نہیں)۔';

  @override
  String get w13WelcomeDesk3 =>
      'تصدیق کے بعد آپ کی ملاقاتیں اور ہیلتھ کارڈ یہاں نظر آئیں گے۔';

  @override
  String get w13WelcomeGoHome => 'میرے ہوم پیج پر جائیں';

  @override
  String get w13WelcomeStartOver => 'دوبارہ شروع کریں';

  @override
  String get w13WelcomeSetupTitle => 'آپ اپنی پروفائل کیسے بنانا چاہیں گے؟';

  @override
  String get w13WelcomeSetupBody =>
      'آپ کی صحت کی تاریخ آپ کے ڈاکٹر کی مدد کرتی ہے۔ آپ اسے ابھی یا پہلی ملاقات پر شامل کر سکتے ہیں۔';

  @override
  String get w13WelcomeSelfOnboard => 'ابھی بنائیں';

  @override
  String get w13WelcomeSelfOnboardHint =>
      'تقریباً 10 سے 15 منٹ۔ کسی بھی وقت محفوظ کر کے بعد میں جاری رکھیں۔';

  @override
  String get w13WelcomeDefer => 'میرا ڈاکٹر پہلی ملاقات پر میری مدد کرے گا';

  @override
  String get w13WelcomeDeferHint => 'ابھی ہمیں صرف چند بنیادی معلومات چاہییں۔';

  @override
  String get w13WelcomeSearchAgain => 'اپنا کلینک ریکارڈ دوبارہ تلاش کریں';

  @override
  String get w13WelcomeNoticeNoMatch =>
      'لنک کرنے کے لیے کوئی کلینک ریکارڈ نہیں ملا۔ آپ ابھی اپنی پروفائل بنا سکتے ہیں، یا پہلی ملاقات پر ڈاکٹر سے مدد لے سکتے ہیں۔';

  @override
  String get w13WelcomeNoticeNotMe =>
      'بتانے کا شکریہ۔ وہ ریکارڈ محفوظ رہے گا۔ آئیں آپ کی اپنی پروفائل بنائیں۔';

  @override
  String get w13WelcomeNoticeExistingRecord =>
      'لگتا ہے کسی کلینک نے آپ کا ریکارڈ پہلے ہی بنایا ہوا ہے۔ اسے یہاں تلاش کر کے اپنے اکاؤنٹ سے لنک کریں۔';

  @override
  String get w13WelcomeNoticeOtpUnavailable =>
      'اس ریکارڈ کے لیے کوڈ نہیں بھیجا جا سکتا۔ ریسپشن آپ کی شناخت چیک کر کے اسے لنک کر سکتا ہے۔';

  @override
  String get w13WelcomeNoticeLocked =>
      'آپ کی حفاظت کے لیے یہ ریکارڈ اب صرف ریسپشن پر اصل شناختی کارڈ کی جانچ کے بعد لنک ہو سکتا ہے۔';

  @override
  String get w13WelcomeNoticeCannotLink =>
      'یہ ریکارڈ آن لائن لنک نہیں ہو سکتا۔ ریسپشن آپ کی شناخت چیک کر کے اسے لنک کر دے گا۔';

  @override
  String get w13WelcomeIdentityTitle => 'چند بنیادی معلومات';

  @override
  String get w13WelcomeIdentityBody =>
      'کلینک کو آپ کی پہچان کے لیے یہ معلومات درکار ہیں۔';

  @override
  String get w13WelcomeGivenName => 'پہلا نام';

  @override
  String get w13WelcomeFamilyName => 'خاندانی نام';

  @override
  String get w13WelcomeIdDocument => 'شناختی دستاویز';

  @override
  String get w13WelcomeIdCnic => 'شناختی کارڈ';

  @override
  String get w13WelcomeIdBform => 'ب فارم (بچے کے لیے)';

  @override
  String get w13WelcomeIdPassport => 'پاسپورٹ';

  @override
  String get w13WelcomeIdNone => 'ابھی میرے پاس نہیں ہے';

  @override
  String get w13WelcomeIdNumber => 'شناختی نمبر';

  @override
  String get w13WelcomeNoIdReason => 'کیوں نہیں؟';

  @override
  String get w13NoIdNotIssued => 'میرا شناختی کارڈ ابھی جاری نہیں ہوا';

  @override
  String get w13NoIdChild => 'یہ بچہ ہے جس کا ابھی ب فارم نہیں بنا';

  @override
  String get w13NoIdLost => 'میرا شناختی کارڈ گم ہو گیا یا مدت ختم ہو گئی';

  @override
  String get w13NoIdShowAtVisit => 'میں ملاقات پر اپنا شناختی کارڈ دکھاؤں گا';

  @override
  String get w13WelcomeIntakeTitle => 'اگلا مرحلہ: آپ کی صحت کی تاریخ';

  @override
  String get w13WelcomeIntakeBody =>
      'الرجی، دواؤں، پرانی بیماریوں اور اپنے خاندان کے بارے میں بتائیں۔ اس میں تقریباً 10 سے 15 منٹ لگتے ہیں، اور ہر حصہ ساتھ ساتھ محفوظ ہوتا ہے۔';

  @override
  String get w13WelcomeIntakeCta => 'میری صحت کی تاریخ شروع کریں';

  @override
  String get w13WelcomeWaitingTitle => 'فی الحال سب تیار ہے';

  @override
  String get w13WelcomeWaitingBody =>
      'آپ کا ڈاکٹر یا ریسپشن پہلی ملاقات پر آپ کی صحت کی تاریخ شامل کرنے میں مدد کرے گا۔ آپ ابھی ملاقات بُک کر سکتے ہیں۔';

  @override
  String get w13WelcomeBookVisit => 'ڈاکٹر تلاش کریں اور ملاقات بُک کریں';

  @override
  String get w13WelcomeProgressLabel => 'پروفائل بنانے کی پیش رفت';

  @override
  String get w13CardStartTitle => 'اپنی صحت کی پروفائل بنائیں';

  @override
  String get w13CardStartBody => 'شروع کرنے کے لیے ایک سوال کا جواب دیں۔';

  @override
  String get w13CardStart => 'شروع کریں';

  @override
  String get w13CardContinue => 'جاری رکھیں';

  @override
  String get w13CardFindTitle => 'اپنا کلینک ریکارڈ تلاش کریں';

  @override
  String get w13CardFindBody =>
      'کلینک کا بنایا ہوا ریکارڈ تلاش کرنے کے لیے اپنا شناختی کارڈ نمبر درج کریں۔';

  @override
  String get w13CardConfirmTitle => 'کیا یہ آپ کا ریکارڈ ہے؟';

  @override
  String get w13CardConfirmBody =>
      'ملنے والا ریکارڈ دیکھیں اور اسے اپنے اکاؤنٹ سے لنک کریں۔';

  @override
  String get w13CardCodeTitle => 'اپنا کلینک ریکارڈ لنک کریں';

  @override
  String get w13CardCodeBody => 'کلینک کا دیا ہوا کوڈ درج کریں۔';

  @override
  String get w13CardEnterCode => 'کوڈ درج کریں';

  @override
  String get w13CardOtpTitle => 'اپنا ایک بار کا کوڈ درج کریں';

  @override
  String get w13CardOtpBody => 'ہم نے کلینک کے پاس موجود فون پر کوڈ بھیجا ہے۔';

  @override
  String get w13CardDeskBody =>
      'اگلی ملاقات پر اپنا اصل شناختی کارڈ ساتھ لائیں۔';

  @override
  String get w13CardWhatToBring => 'کیا ساتھ لانا ہے';

  @override
  String get w13CardChooseBody => 'ابھی کریں یا ڈاکٹر کے ساتھ، یہ منتخب کریں۔';

  @override
  String get w13CardIdentityTitle => 'اپنی بنیادی معلومات درج کریں';

  @override
  String get w13CardIdentityBody => 'نام، تاریخ پیدائش اور فون نمبر۔';

  @override
  String get w13CardIntakeTitle => 'اپنی صحت کی تاریخ شامل کریں';

  @override
  String get w13CardIntakeBody =>
      'تقریباً 10 سے 15 منٹ۔ محفوظ کریں اور کسی بھی وقت واپس آئیں۔';

  @override
  String get w13CardWaitingTitle => 'آپ کا ڈاکٹر مکمل کرنے میں مدد کرے گا';

  @override
  String get w13CardWaitingBody =>
      'ہم آپ کی پہلی ملاقات پر آپ کی صحت کی تاریخ مکمل کریں گے۔';

  @override
  String get w13CardDetails => 'تفصیل';

  @override
  String get w13RegDoctorSolo => 'ڈاکٹر (اپنا کلینک)';

  @override
  String get w13RegDentistSolo => 'ڈینٹسٹ (اپنا کلینک)';

  @override
  String get w13RegSoloNote =>
      'ای میل کی تصدیق کے بعد آپ اپنا PMDC سرٹیفکیٹ اور ڈگری اپ لوڈ کریں گے۔ مریضوں کے وقت لینے سے پہلے ایک جائزہ کار ان کی جانچ کرے گا۔';

  @override
  String get w13PoTitle => 'پریکٹس کی تصدیق';

  @override
  String get w13PoIntro =>
      'مریضوں کے وقت لینے سے پہلے Wumi کا جائزہ کار آپ کی PMDC رجسٹریشن اور قابلیت کی جانچ کرتا ہے۔';

  @override
  String get w13PoAlreadySent =>
      'آپ کے دستاویزات جائزہ کار کے پاس ہیں۔ تازہ صورتحال کے لیے اسٹیٹس دیکھیں۔';

  @override
  String get w13PoTypeMedical => 'ڈاکٹر';

  @override
  String get w13PoTypeDental => 'ڈینٹسٹ';

  @override
  String get w13PoPmdcNumber => 'PMDC رجسٹریشن نمبر';

  @override
  String get w13PoPmdcHelp => 'بالکل ویسے جیسے چھپا ہے، مثلاً 12345-P';

  @override
  String get w13PoCategory => 'رجسٹریشن کی قسم';

  @override
  String get w13PoCatFull => 'مکمل';

  @override
  String get w13PoCatPermanent => 'مستقل';

  @override
  String get w13PoCatTemporary => 'عارضی';

  @override
  String get w13PoNameOnRegister => 'PMDC رجسٹر پر درج آپ کا نام';

  @override
  String get w13PoFatherName => 'رجسٹر پر والد کا نام (اختیاری)';

  @override
  String get w13PoCnic => 'آپ کا شناختی کارڈ نمبر (13 ہندسے)';

  @override
  String get w13PoCnicNote => 'صرف PMDC رجسٹر سے ملانے کے لیے استعمال ہوتا ہے۔';

  @override
  String get w13PoSpecialties => 'آپ کی PMDC اسپیشلٹیز (زیادہ سے زیادہ 5)';

  @override
  String w13PoQualificationFor(String name) {
    return '$name کی قابلیت';
  }

  @override
  String get w13PoDegree => 'ڈگری (مثلاً FCPS)';

  @override
  String get w13PoInstitution => 'ادارہ';

  @override
  String get w13PoYear => 'ڈگری ملنے کا سال';

  @override
  String get w13PoCertificate => 'سرٹیفکیٹ';

  @override
  String get w13PoDocsTitle => 'دستاویزات';

  @override
  String get w13PoFileTypes => 'PDF، JPG، PNG یا WebP، ہر فائل 10 MB تک۔';

  @override
  String get w13PoDocPmdc => 'PMDC سرٹیفکیٹ';

  @override
  String get w13PoDocDegree => 'بنیادی ڈگری (MBBS)';

  @override
  String get w13PoDocDegreeDental => 'بنیادی ڈگری (BDS)';

  @override
  String get w13PoDocCnicFront => 'شناختی کارڈ کا سامنے کا رخ (اختیاری)';

  @override
  String get w13PoDocCnicBack => 'شناختی کارڈ کا پچھلا رخ (اختیاری)';

  @override
  String get w13PoDocPhoto => 'کلینک کی تصویر (اختیاری)';

  @override
  String get w13PoUpload => 'اپ لوڈ کریں';

  @override
  String get w13PoReplace => 'تبدیل کریں';

  @override
  String get w13PoRequired => 'ضروری';

  @override
  String get w13PoMissing =>
      'نشان زدہ خانے بھریں اور ضروری دستاویزات اپ لوڈ کریں۔';

  @override
  String get w13PoSubmit => 'جانچ کے لیے بھیجیں';

  @override
  String get w13PoStatusTitle => 'تصدیق کی صورتحال';

  @override
  String get w13PoReviewerNote => 'جائزہ کار کا نوٹ';

  @override
  String get w13PoContinueForm => 'اپنے دستاویزات بھیجیں';

  @override
  String get w13PoSendUpdate => 'تازہ معلومات بھیجیں';

  @override
  String get w13PoRefresh => 'دوبارہ دیکھیں';

  @override
  String get w13PoStNotStartedTitle => 'اپنے دستاویزات بھیجیں';

  @override
  String get w13PoStNotStartedBody =>
      'شروع کرنے کے لیے اپنی PMDC تفصیلات اور دستاویزات شامل کریں۔';

  @override
  String get w13PoStSubmittedTitle => 'جانچ کے لیے بھیج دیا گیا';

  @override
  String get w13PoStSubmittedBody =>
      'Wumi کا جائزہ کار آپ کی رجسٹریشن کی جانچ کرے گا۔ نتیجہ دیکھنے کے لیے یہاں واپس آئیں۔';

  @override
  String get w13PoStInReviewTitle => 'جانچ جاری ہے';

  @override
  String get w13PoStInReviewBody =>
      'جائزہ کار اس وقت آپ کی رجسٹریشن کی جانچ کر رہا ہے۔';

  @override
  String get w13PoStNeedsInfoTitle => 'ہمیں مزید معلومات درکار ہیں';

  @override
  String get w13PoStNeedsInfoBody =>
      'جائزہ کار کا نوٹ پڑھیں، پھر تازہ معلومات بھیجیں۔';

  @override
  String get w13PoStApprovedTitle => 'آپ کی تصدیق ہو گئی';

  @override
  String get w13PoStApprovedBody =>
      'اپنی پریکٹس کی تیاری مکمل کریں: اوقات، فیس، خدمات اور عوامی پروفائل۔';

  @override
  String get w13PoStRejectedTitle => 'منظور نہیں ہوا';

  @override
  String get w13PoStRejectedBody =>
      'نیچے وجہ پڑھیں۔ اگر آپ کے خیال میں یہ غلط ہے تو Wumi سپورٹ سے رابطہ کریں۔';

  @override
  String get w13PoStSuspendedTitle => 'پریکٹس معطل';

  @override
  String get w13PoStSuspendedBody =>
      'ابھی مریض آپ سے وقت نہیں لے سکتے۔ نیچے وجہ پڑھیں اور Wumi سپورٹ سے رابطہ کریں۔';

  @override
  String get w13PoStExpiredTitle => 'رجسٹریشن کی مدت ختم';

  @override
  String get w13PoStExpiredBody =>
      'ہمارے ریکارڈ میں آپ کی PMDC رجسٹریشن کی مدت ختم ہو چکی ہے۔ تجدید کے لیے Wumi سپورٹ سے رابطہ کریں۔';

  @override
  String get w13PoSetupTitle => 'پریکٹس کی تیاری';

  @override
  String get w13PoSetupPractice => 'کلینک کا نام اور پتہ';

  @override
  String get w13PoSetupHours => 'اوقات کار';

  @override
  String get w13PoSetupFee => 'فیس اور معائنے کی اقسام';

  @override
  String get w13PoSetupServices => 'خدمات';

  @override
  String get w13PoSetupProfile => 'عوامی پروفائل';

  @override
  String get w13PoSetupPublish => 'پروفائل شائع کرنے کے لیے بھیجیں';

  @override
  String get w13PoOpenWebSetup => 'ویب پر پریکٹس کی تیاری کھولیں';

  @override
  String get w13PoWebSetupHint =>
      'پریکٹس کی تیاری Wumi ویب سائٹ پر ہے۔ وہاں اسی اکاؤنٹ سے سائن ان کریں اور Practice setup کھولیں۔';
}
