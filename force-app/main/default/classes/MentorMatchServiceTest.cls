@IsTest
private class MentorMatchServiceTest {

    // Test data uses plain Accounts. The rule only reads Account Id and
    // Background_Check_Status__c, so Person Account setup is not needed here.
    private static Account acct(String name, String check) {
        Account a = new Account(Name = name, Background_Check_Status__c = check);
        insert a;
        return a;
    }

    private static Program oneToOne() {
        Program p = new Program(Name = 'One-to-One Mentoring');
        insert p;
        return p;
    }

    private static Account youth(Program p, String name, String enrollmentStatus) {
        Account y = acct(name, null);
        if (enrollmentStatus != null) {
            insert new ProgramEnrollment(
                Name = name + ' - One-to-One', ProgramId = p.Id,
                AccountId = y.Id, Status = enrollmentStatus
            );
        }
        return y;
    }

    private static Mentor_Match__c match(Account mentor, Account youth, String status) {
        return new Mentor_Match__c(
            Mentor__c = mentor.Id, Youth__c = youth.Id,
            Status__c = status, Start_Date__c = Date.today()
        );
    }

    private static void assertRefused(Database.SaveResult r, String fragment) {
        System.assert(!r.isSuccess(), 'Expected the match to be refused');
        System.assert(r.getErrors()[0].getMessage().contains(fragment),
            'Unexpected message: ' + r.getErrors()[0].getMessage());
    }

    @IsTest
    static void acceptsClearedMentorForWaitingYouth() {
        Program p = oneToOne();
        Account mentor = acct('Mentor A', 'Cleared');
        Account grace = youth(p, 'Grace', 'Waiting');
        Database.SaveResult r = Database.insert(match(mentor, grace, 'Active'), false);
        System.assert(r.isSuccess(), 'A waiting youth must be matchable');
    }

    @IsTest
    static void refusesThirdMatchWhenMentorIsAtLimit() {
        Program p = oneToOne();
        Account mentor = acct('Mentor B', 'Cleared');
        insert match(mentor, youth(p, 'Y1', 'Active'), 'Active');
        insert match(mentor, youth(p, 'Y2', 'Active'), 'Active');
        Database.SaveResult r = Database.insert(match(mentor, youth(p, 'Y3', 'Active'), 'Active'), false);
        assertRefused(r, 'active matches');
    }

    @IsTest
    static void refusesMentorWhoseCheckIsPending() {
        Program p = oneToOne();
        Account daniel = acct('Daniel', 'Pending');
        Database.SaveResult r = Database.insert(match(daniel, youth(p, 'Y1', 'Active'), 'Active'), false);
        assertRefused(r, 'background check is not cleared');
    }

    @IsTest
    static void refusesSameMentorAndYouthTwice() {
        Program p = oneToOne();
        Account mentor = acct('Mentor C', 'Cleared');
        Account y = youth(p, 'Y1', 'Active');
        insert match(mentor, y, 'Active');
        Database.SaveResult r = Database.insert(match(mentor, y, 'Active'), false);
        assertRefused(r, 'already matched with this youth');
    }

    @IsTest
    static void refusesYouthWithoutEnrollment() {
        Program p = oneToOne();
        Account mentor = acct('Mentor D', 'Cleared');
        Database.SaveResult r = Database.insert(match(mentor, youth(p, 'Mia', null), 'Active'), false);
        assertRefused(r, 'not enrolled');
    }

    @IsTest
    static void refusesYouthWithClosedEnrollment() {
        Program p = oneToOne();
        Account mentor = acct('Mentor E', 'Cleared');
        Database.SaveResult r = Database.insert(match(mentor, youth(p, 'Ruby', 'Closed'), 'Active'), false);
        assertRefused(r, 'not enrolled');
    }

    @IsTest
    static void countsMatchesInsertedTogether() {
        Program p = oneToOne();
        Account mentor = acct('Mentor F', 'Cleared');
        List<Mentor_Match__c> batch = new List<Mentor_Match__c>{
            match(mentor, youth(p, 'Y1', 'Active'), 'Active'),
            match(mentor, youth(p, 'Y2', 'Active'), 'Active'),
            match(mentor, youth(p, 'Y3', 'Active'), 'Active')
        };
        List<Database.SaveResult> results = Database.insert(batch, false);
        System.assert(results[0].isSuccess());
        System.assert(results[1].isSuccess());
        assertRefused(results[2], 'active matches');
    }

    @IsTest
    static void refusesReactivatingEndedMatchWhenMentorIsAtLimit() {
        Program p = oneToOne();
        Account mentor = acct('Mentor G', 'Cleared');
        insert match(mentor, youth(p, 'Y1', 'Active'), 'Active');
        insert match(mentor, youth(p, 'Y2', 'Active'), 'Active');
        Mentor_Match__c ended = match(mentor, youth(p, 'Y3', 'Active'), 'Ended');
        insert ended; // ended matches are not checked
        ended.Status__c = 'Active';
        assertRefused(Database.update(ended, false), 'active matches');
    }

    @IsTest
    static void doesNotBlockEditsToExistingOverLimitMatches() {
        Program p = oneToOne();
        Account gloria = acct('Gloria', 'Cleared');
        MentorMatchService.skip = true; // build data that already breaks the rule
        List<Mentor_Match__c> existing = new List<Mentor_Match__c>{
            match(gloria, youth(p, 'Y1', 'Active'), 'Active'),
            match(gloria, youth(p, 'Y2', 'Active'), 'Active'),
            match(gloria, youth(p, 'Y3', 'Active'), 'Active')
        };
        insert existing;
        MentorMatchService.skip = false;

        existing[0].Start_Date__c = Date.today().addDays(-30);
        Database.SaveResult r = Database.update(existing[0], false);
        System.assert(r.isSuccess(), 'Editing an existing match must not be blocked');
    }
}