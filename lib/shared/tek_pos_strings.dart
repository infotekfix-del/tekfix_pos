/// Texts shared by the staff billing and attendance screens.
class TekStrings {
  TekStrings._();

  // App & Shop
  static const appTitle = 'TEKFIX ERP & POS';
  static const shopName = 'TEKFIX MOBILE HUB';

  // Navigation
  static const tabAttendance = 'ഹാജർ';
  static const tabRepairs = 'സർവീസ്';
  static const tabAlerts = 'അറിയിപ്പുകൾ';
  static const tabPos = 'സെയിൽസ്';
  static const tabApprovals = 'അറ്റൻഡൻസ് അംഗീകാരം';

  // Gating & Lock Banner
  static const posLockedTitle = 'പി.ഒ.എസ് ലോക്ക് ചെയ്തിരിക്കുന്നു';
  static const posLockedBanner =
      'ഡ്യൂട്ടി ആരംഭിക്കാൻ ദയവായി അറ്റൻഡൻസ് രേഖപ്പെടുത്തുക';
  static const posLockedSub =
      'സെയിൽസ്, ബില്ലിംഗ് എന്നിവ ഉപയോഗിക്കാൻ ഇന്നത്തെ ചെക്ക്-ഇൻ പൂർത്തിയാക്കുക.';
  static const btnCheckInNow = 'ചെക്ക്-ഇൻ ചെയ്യുക';

  // Attendance Badges
  static const badgePendingApproval =
      'അറ്റൻഡൻസ് രേഖപ്പെടുത്തി';
  static const badgeApproved = 'അറ്റൻഡൻസ് അംഗീകരിച്ചു';
  static const badgeRejected = 'അറ്റൻഡൻസ് നിരസിച്ചു';
  static const badgeAdjusted = 'സമയം തിരുത്തി';

  // Shift & Duty Stages
  static const shiftStarted = 'ഷിഫ്റ്റ് ആരംഭിച്ചു (Shift Started)';
  static const dutyFull = 'പൂർണ്ണ ഡ്യൂട്ടി';
  static const dutyHalf = 'ഹാഫ് ഡേ ഡ്യൂട്ടി';
  static const dutyShort = 'പൂർണ്ണമല്ലാത്ത ഡ്യൂട്ടി';
  static const dutyNeedsReview = 'പരിശോധന ആവശ്യമാണ്';
  static const lateArrival = 'വൈകിയെത്തി';
  static const onTimeArrival = 'കൃത്യസമയത്ത്';

  // Cash Register & Shift End
  static const cashRegisterTitle =
      'ഷിഫ്റ്റ്-എൻഡ് ക്യാഷ് രജിസ്റ്റർ (Shift-End Cash Register)';
  static const cashRegisterDesc =
      'ഡ്യൂട്ടി അവസാനിപ്പിക്കുന്നതിന് മുമ്പ് ഡ്രോയറിലുള്ള തുക എണ്ണി തിട്ടപ്പെടുത്തുക.';
  static const labelShiftSales = 'ഷിഫ്റ്റിലെ ആകെ വിൽപ്പന (Shift Sales Total)';
  static const labelExpectedCash =
      'പ്രതീക്ഷിക്കുന്ന ക്യാഷ്';
  static const labelClosingCash = 'ഡ്രോയറിലുള്ള ക്യാഷ്';
  static const labelDifference = 'വ്യത്യാസം';
  static const labelMismatch =
      'തുകയിൽ വ്യത്യാസമുണ്ട്';
  static const labelMatched = 'തുക കൃത്യമാണ്';
  static const btnConfirmCheckOut =
      'ചെക്ക്-ഔട്ട് സ്ഥിരീകരിക്കുക';

  // Pricing & Price Floor
  static const errPriceBelowFloor =
      'വില ₹{min}-ൽ താഴെ നൽകാൻ കഴിയില്ല';
  static const btnRequestOwnerApproval =
      'ഉടമസ്ഥന്റെ അനുമതി ചോദിക്കുക';
  static const pinApprovalTitle = 'ഉടമസ്ഥന്റെ പിൻ നൽകുക';
  static const pinApprovalSub =
      'ഫ്ലോർ വിലയേക്കാൾ കുറഞ്ഞ നിരക്കിൽ വിൽക്കാൻ ഉടമസ്ഥന്റെ 4-അക്ക പിൻ നൽകുക.';
  static const errInvalidPin =
      'തെറ്റായ പിൻ (Invalid PIN. Attempts remaining: {left})';
  static const errPinLocked =
      '3 തവണ തെറ്റായ പിൻ നൽകി. 15 മിനിറ്റ് കാത്തിരിക്കുക';

  // Catalog & Cart
  static const searchItems =
      'സാധനങ്ങൾ തിരയുക...';
  static const inStock = 'സ്റ്റോക്കുണ്ട്';
  static const lowStock = 'കുറഞ്ഞ സ്റ്റോക്ക്';
  static const outOfStock = 'സ്റ്റോക്കില്ല';
  static const addToCart = 'കാർട്ടിലേക്ക് ചേർക്കുക';
  static const cartTitle = 'ഷോപ്പിംഗ് കാർട്ട്';
  static const emptyCart = 'കാർട്ട് ശൂന്യമാണ്';
  static const subtotal = 'ഉപതുക';
  static const discount = 'ഡിസ്കൗണ്ട്';
  static const grandTotal = 'ആകെ തുക';
  static const customerDetails =
      'കസ്റ്റമർ വിവരങ്ങൾ';
  static const customerName = 'പേര്';
  static const customerPhone = 'ഫോൺ നമ്പർ';

  // Payment
  static const paymentMode = 'പേയ്‌മെന്റ് രീതി';
  static const payCash = 'ക്യാഷ്';
  static const payUpi = 'യു.പി.ഐ / ക്യു.ആർ';
  static const payCard = 'കാർഡ്';
  static const paySplit = 'സ്പ്ലിറ്റ്';
  static const cashReceived = 'ലഭിച്ച തുക';
  static const changeDue = 'തിരികെ നൽകേണ്ട തുക';
  static const upiScanPrompt =
      'ക്യു.ആർ കോഡ് സ്കാൻ ചെയ്ത് പണമടയ്ക്കുക';
  static const btnPaymentReceived =
      'പണം ലഭിച്ചു എന്ന് സ്ഥിരീകരിക്കുക';
  static const btnCompleteSale = 'വിൽപ്പന പൂർത്തിയാക്കുക';

  // Receipt & Print
  static const saleSuccessTitle = 'വിൽപ്പന പൂർത്തിയായി';
  static const invoiceNo = 'ഇൻവോയ്സ് നമ്പർ';
  static const btnShareWhatsApp = 'വാട്സാപ്പിൽ അയക്കുക';
  static const btnPrintThermal = 'പ്രിന്റ് ചെയ്യുക';
  static const btnNewSale = 'പുതിയ വിൽപ്പന';

  // Approvals (Owner)
  static const approvalsTitle = 'അറ്റൻഡൻസ് അംഗീകാരങ്ങൾ';
  static const pendingApprovalsCount = '{count} അംഗീകാരം കാത്തിരിക്കുന്നു';
  static const btnApproveAll = 'എല്ലാം അംഗീകരിക്കുക';
  static const btnApprove = 'മാറ്റങ്ങൾ വരുത്താതെ അംഗീകരിക്കുക';
  static const btnAdjustOrReject =
      'സമയം തിരുത്തുകയോ നിരസിക്കുകയോ ചെയ്യുക';
  static const adjustDialogTitle = 'സമയം തിരുത്തുക';
  static const rejectDialogTitle = 'അറ്റൻഡൻസ് നിരസിക്കുക';
  static const labelAdjustReason =
      'തിരുത്തലിനുള്ള കാരണം';
  static const labelRejectReason =
      'നിരസിക്കാനുള്ള കാരണം';
  static const labelOriginalTime = 'യഥാർത്ഥ സമയം';
  static const labelAdjustedTime = 'പുതിയ സമയം';
  static const revokeAccessPrompt =
      'സ്റ്റാഫിന്റെ സെയിൽസ് ആക്സസ് ഇപ്പോൾ തന്നെ ബ്ലോക്ക് ചെയ്യണോ?';
  static const pendingMoreThan24h =
      '24 മണിക്കൂറിലധികം ബാക്കി';

  // Payroll
  static const payrollPendingWarning =
      'ശ്രദ്ധിക്കുക: {count} ദിവസത്തെ ഹാജർ ഉടമസ്ഥൻ അംഗീകരിക്കാൻ ബാക്കിയുണ്ട് (Pending: {count} days, not counted in payroll yet)';
}
