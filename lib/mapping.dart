/// Portal field mapping - the only file you may need to edit.
/// 'label:First Name'                   control next to that on-screen caption (no HTML id needed)
/// 'label:Tole/Village|in:Permanent Address'  same, limited to a section
/// 'label:Telephone No. 1|n:1'          the 2nd match (0-based)
/// '#id' / '[name="..."]'               exact CSS selector;  '#REPLACE_x' = not mapped, skipped
/// If Auto-Fill reports "Not found: ...", replace that entry with a real selector.
class PortalFieldMapping {
  static const portalUrl = 'http://dainikinv.luniva.info.np/Share/MemberEntry';

  static bool isPlaceholder(String sel) => sel.startsWith('#REPLACE');

  // NOTE: the portal spells the caption "VDC/Muncipality" (typo), so we match only the start "VDC/Mun".
  static const _perm = '|in:Permanent Address';
  static const _temp = '|in:Temporary Address';

  /// Member field key -> text input / <select> selector.
  static const Map<String, String> textFields = {
    // ---- Basic Info ----
    'accountType': 'label:Account Type',
    'regDate': 'label:Reg. Date',
    'memberType': 'label:Member Type',
    'panNo': 'label:Pan No.',
    'firstName': 'label:First Name',
    'middleName': 'label:Middle Name',
    'lastName': 'label:Last Name',
    'nameNp': 'label:सदस्यको नाम',
    'caste': 'label:जाति',
    'shareType': 'label:Share Type',
    'gender': 'label:Gender',
    'dobBs': 'label:Date of Birth', // portal has one DOB box (yyyy/MM/dd); dobAd is not sent
    'occupation': 'label:Occupation',
    'citizenshipNo': 'label:Citizenship No.',
    'issueDistrict': 'label:Issue District',
    'issueDate': 'label:Issue Date',
    'nationality': 'label:Nationality',
    'nationalityId': 'label:Nationality ID',
    'parentMemberNo': 'label:आमा बुवाको सदस्यता न',
    'mobile1': 'label:Mobile No. 1',
    'mobile2': 'label:Mobile No. 2',
    'tel1': 'label:Telephone No. 1',
    'tel2': 'label:Telephone No. 1|n:1', // the portal shows "Telephone No. 1" twice
    'father': 'label:Father Name',
    'fatherNp': 'label:बुवाको नाम',
    'grandfather': 'label:Grand Father Name',
    'grandfatherNp': 'label:बाजेको नाम',
    // ---- Address Info (permanent) ----
    'permMuni': 'label:VDC/Mun$_perm',
    'permMuniNp': 'label:गा.पा./न.पा.$_perm',
    'permTole': 'label:Tole/Village$_perm',
    'permToleNp': 'label:टोलको नाम$_perm',
    'permWard': 'label:Ward No.$_perm',
    'permWardNp': 'label:वडा न.$_perm',
    'permDistrict': 'label:District$_perm',
    'permState': 'label:Permanent State',
    // ---- Address Info (web) ----
    'email': 'label:Email',
    'website': 'label:Website',
    // ---- Address Info (temporary) ----
    'tempMuni': 'label:VDC/Mun$_temp',
    'tempMuniNp': 'label:गा.पा./न.पा.$_temp',
    'tempTole': 'label:Tole/Village$_temp',
    'tempToleNp': 'label:टोलको नाम$_temp',
    'tempWard': 'label:Ward No.$_temp',
    'tempWardNp': 'label:वडा न.$_temp',
    'tempDistrict': 'label:District$_temp',
    'tempState': 'label:Temporary State',
    // ---- Other Info ----
    'mother': 'label:Mother Name',
    'motherNp': 'label:आमाको नाम',
    'spouse': 'label:Spouse Name',
    'spouseNp': 'label:Spouse Name (नेपाली)',
    'spouseOcc': 'label:Spouse Occupation',
    'sons': 'label:Name Of Sons',
    'daughters': 'label:Daughters Names',
    'fatherInLaw': 'label:Father in Law',
    'fatherInLawNp': 'label:Father in Law (नेपाली)',
    'motherInLaw': 'label:Mother in Law',
    'motherInLawNp': 'label:Mother in Law (नेपाली)',
    'nominee': 'label:Nominee Name',
    'nomineeNp': 'label:हकवालाको नाम',
    'nomineeCitNo': 'label:Nominee Citizenship No.',
    'nomineeIssueDistrict': 'label:Nominee Issue District',
    'nomineeIssueDate': 'label:Nominee Issue Date',
    'nomineeDobBs': 'label:Nominee Date of Birth',
    'relation': 'label:Relation',
    'introducedBy': 'label:Introduced By',
    'education': 'label:Educational Status',
    'marital': 'label:Marital Status',
    'votingId': 'label:Voting Id',
    'otherInfo': 'label:Other Info|in:Extra Details',
    'otherInfo2': 'label:Other Info 2',
    'incomeSource': 'label:Income Source',
    'purpose': 'label:सहकारीमा सदस्य बन्नुको उदेश्य',
    'otherCoop': 'label:आफै अर्को सहकारीको सदस्य भएमा',
    // ---- Bottom bar ----
    'updateMiti': 'label:Update Miti',
    'annualTrans': 'label:Annual_Trans',
    'kymType': 'label:KYM Type',
    'memberStatus': 'label:Status',
    // ---- Group & Unit / Company Details (tabs not yet seen: set real selectors) ----
    'groupName': '#REPLACE_groupName',
    'unit': '#REPLACE_unit',
    'collector': '#REPLACE_collector',
    'company': '#REPLACE_company',
    'designation': '#REPLACE_designation',
    'officeAddress': '#REPLACE_officeAddress',
  };

  /// Checkbox selectors (value comes from the member's switch).
  static const Map<String, String> checkboxes = {
    'kymUpdate': 'label:KYM Update',
  };

  /// Image key -> selectors tried in order. 'file:key' finds the <input type=file> by the words around it
  /// (photo / signature / nominee / citizenship); 'file:3' = the 4th file input on the page.
  static const Map<String, List<String>> fileInputs = {
    'photo': ['label:Member Photo', 'file:photo'],
    'signature': ['label:Member Signature', 'file:signature'],
    'nominee': ['label:Nominee Photo', 'file:nominee'],
    'citizenship': ['label:Member Citizenship', 'file:citizenship'],
    'nomineeCitizenship': ['label:Nominee Citizenship', 'file:nomineeCitizenship'],
  };
}
