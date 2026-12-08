/// Accounts created by Google's robots, not by people: the Play Console
/// pre-launch report (Firebase Test Lab) signs in with these after every
/// upload to a testing track. The admin panel leaves them out of its user
/// list.
bool isTestLabAccount(String email) =>
    email.trim().toLowerCase().endsWith('@cloudtestlabaccounts.com');
