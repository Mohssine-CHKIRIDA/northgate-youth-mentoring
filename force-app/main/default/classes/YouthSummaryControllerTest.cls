@IsTest
private class YouthSummaryControllerTest {

    private static Program shProgram;
    private static Benefit shBenefit;

    // ---------- helpers ----------
    private static void useSettings() {
        YouthSummaryController.settingOverride = new Northgate_Setting__mdt(
            Flag_Days__c = 21, Meetings_Shown__c = 5, Match_Limit__c = 2,
            Term_Start__c = Date.today().addDays(-100), Term_End__c = Date.today().addDays(60)
        );
    }

    private static Account person(String first, String last, String role) {
        Id rt = [SELECT Id FROM RecordType WHERE SObjectType = 'Account' AND IsPersonType = true LIMIT 1].Id;
        Account a = new Account(FirstName = first, LastName = last, RecordTypeId = rt,
            Northgate_Role__c = role, Phone = '216-555-0100');
        insert a;
        return [SELECT Id, Name, PersonContactId FROM Account WHERE Id = :a.Id];
    }

    private static Account household(String name, Account youth, Account guardian) {
        Account hh = new Account(Name = name);
        insert hh;
        List<AccountContactRelation> rels = new List<AccountContactRelation>{
            new AccountContactRelation(AccountId = hh.Id, ContactId = youth.PersonContactId, Roles = 'Youth')
        };
        if (guardian != null) {
            rels.add(new AccountContactRelation(AccountId = hh.Id, ContactId = guardian.PersonContactId, Roles = 'Guardian'));
        }
        insert rels;
        return hh;
    }

    private static void enroll(Account a, String programName, String status, Date start) {
        Program p = programName == 'Saturday Study Hall' && shProgram != null
            ? shProgram : new Program(Name = programName);
        if (p.Id == null) { insert p; }
        insert new ProgramEnrollment(Name = a.Name + ' - ' + programName, ProgramId = p.Id,
            AccountId = a.Id, Status = status, StartDate = start);
    }

    private static Mentor_Match__c match(Account mentor, Account youth, Date start) {
        Mentor_Match__c m = new Mentor_Match__c(Mentor__c = mentor.Id, Youth__c = youth.Id,
            Status__c = 'Active', Start_Date__c = start);
        insert m;
        return m;
    }

    private static void meetings(Mentor_Match__c m, List<Integer> daysAgo) {
        List<Mentoring_Meeting__c> ms = new List<Mentoring_Meeting__c>();
        for (Integer d : daysAgo) {
            ms.add(new Mentoring_Meeting__c(Mentor_Match__c = m.Id,
                Meeting_Date__c = Date.today().addDays(-d), Duration_minutes__c = 45));
        }
        insert ms;
    }

    // Returns sessions, index 0 = most recent Saturday.
    private static List<BenefitSession> studyHall(Integer n) {
        shProgram = new Program(Name = 'Saturday Study Hall');
        insert shProgram;
        BenefitType bt = new BenefitType(Name = 'Study Hall type (test)', ProcessType = 'ProgramManagement');
        insert bt;
        shBenefit = new Benefit(Name = 'Homework Help (test)', BenefitTypeId = bt.Id,
            ProgramId = shProgram.Id, IsActive = true);
        insert shBenefit;
        Datetime first = Datetime.newInstance(Date.today().addDays(-7 * n), Time.newInstance(9, 0, 0, 0));
        BenefitSchedule sch = new BenefitSchedule(Name = 'Study Hall (test)', BenefitId = shBenefit.Id,
            FirstSessionStartDateTime = first, FirstSessionEndDateTime = first.addHours(3),
            DefaultBenefitQuantity = 1);
        insert sch;
        // In case the platform generated sessions for the schedule, start from a clean slate.
        delete [SELECT Id FROM BenefitSession WHERE BenefitScheduleId = :sch.Id];
        List<BenefitSession> ss = new List<BenefitSession>();
        for (Integer i = 0; i < n; i++) {
            Datetime st = Datetime.newInstance(Date.today().addDays(-7 * (i + 1)), Time.newInstance(9, 0, 0, 0));
            ss.add(new BenefitSession(Name = 'Session ' + i, BenefitScheduleId = sch.Id,
                StartDateTime = st, EndDateTime = st.addHours(3), Status = 'Completed'));
        }
        insert ss;
        return ss;
    }

    private static void attend(Account a, List<BenefitSession> sessions) {
        // A Benefit Assignment needs a parent record. This enrollment has no account,
        // so it never shows up in a youth's own enrollment list.
        ProgramEnrollment anchor = new ProgramEnrollment(Name = 'Attendance anchor', ProgramId = shProgram.Id);
        insert anchor;
        BenefitAssignment ba = new BenefitAssignment(EnrolleeId = a.Id, BenefitId = shBenefit.Id,
            ParentRecordId = anchor.Id, StartDateTime = Datetime.now().addDays(-200));
        insert ba;
        List<BenefitDisbursement> ds = new List<BenefitDisbursement>();
        for (BenefitSession s : sessions) {
            ds.add(new BenefitDisbursement(BenefitAssignmentId = ba.Id,
                RecipientId = a.Id, BenefitSessionId = s.Id, DisbursementStatus = 'Completed',
                StartDate = s.StartDateTime, ActualCompletionDate = s.StartDateTime));
        }
        insert ds;
    }

    // ---------- tests ----------
    @IsTest
    static void fullSummary() {
        useSettings();
        Account youth = person('Jay', 'Test', 'Youth');
        Account guardian = person('Kei', 'Test', 'Guardian');
        Account mentor = person('Mar', 'Test', 'Mentor');
        household('Test household', youth, guardian);
        List<BenefitSession> ss = studyHall(5);
        enroll(youth, 'One-to-One Mentoring', 'Active', Date.today().addDays(-90));
        enroll(youth, 'Saturday Study Hall', 'Active', Date.today().addDays(-80));
        meetings(match(mentor, youth, Date.today().addDays(-90)), new List<Integer>{ 8, 22, 36 });
        attend(youth, new List<BenefitSession>{ ss[0], ss[1], ss[3] });

        Test.startTest();
        YouthSummaryController.Summary r = YouthSummaryController.getSummary(youth.Id);
        Test.stopTest();

        System.assert(r.isYouth);
        System.assertEquals('Test household', r.householdLabel);
        System.assertEquals(1, r.guardians.size());
        System.assertEquals(2, r.enrollments.size());
        System.assertEquals(mentor.Name, r.mentor.mentorName);
        System.assertEquals(8, r.mentor.daysSince);
        System.assertEquals(false, r.mentor.flagged);
        System.assertEquals(3, r.mentor.meetings.size());
        System.assertEquals(5, r.studyHall.held);
        System.assertEquals(3, r.studyHall.attended);
        System.assertEquals(true, r.studyHall.cameLast);
        System.assertEquals(true, r.studyHall.registered);
    }

    @IsTest
    static void staleMeetingIsFlagged() {
        useSettings();
        Account youth = person('Yas', 'Test', 'Youth');
        Account mentor = person('Glo', 'Test', 'Mentor');
        meetings(match(mentor, youth, Date.today().addDays(-120)), new List<Integer>{ 27, 41 });
        YouthSummaryController.Summary r = YouthSummaryController.getSummary(youth.Id);
        System.assertEquals(27, r.mentor.daysSince);
        System.assertEquals(true, r.mentor.flagged);
    }

    @IsTest
    static void noMeetingsCountsFromMatchStart() {
        useSettings();
        Account youth = person('Nom', 'Test', 'Youth');
        Account mentor = person('Men', 'Test', 'Mentor');
        match(mentor, youth, Date.today().addDays(-30));
        YouthSummaryController.Summary r = YouthSummaryController.getSummary(youth.Id);
        System.assertEquals(true, r.mentor.countedFromMatchStart);
        System.assertEquals(30, r.mentor.daysSince);
        System.assertEquals(true, r.mentor.flagged);
        System.assertEquals(0, r.mentor.meetings.size());
    }

    @IsTest
    static void waitingEnrollmentShowsSince() {
        useSettings();
        Account youth = person('Gra', 'Test', 'Youth');
        Date since = Date.today().addDays(-60);
        enroll(youth, 'One-to-One Mentoring', 'Waiting', since);
        YouthSummaryController.Summary r = YouthSummaryController.getSummary(youth.Id);
        System.assertEquals(1, r.enrollments.size());
        System.assertEquals(since, r.enrollments[0].waitingSince);
        System.assertEquals(null, r.mentor);
    }

    @IsTest
    static void emptyYouthHasNoSections() {
        useSettings();
        Account youth = person('Emp', 'Test', 'Youth');
        YouthSummaryController.Summary r = YouthSummaryController.getSummary(youth.Id);
        System.assert(r.isYouth);
        System.assertEquals(null, r.householdLabel);
        System.assertEquals(0, r.guardians.size());
        System.assertEquals(0, r.enrollments.size());
        System.assertEquals(null, r.mentor);
        System.assertEquals(0, r.studyHall.attended);
    }

    @IsTest
    static void attendedButNotRegistered() {
        useSettings();
        Account youth = person('Mia', 'Test', 'Youth');
        List<BenefitSession> ss = studyHall(4);
        attend(youth, new List<BenefitSession>{ ss[1], ss[2] });
        YouthSummaryController.Summary r = YouthSummaryController.getSummary(youth.Id);
        System.assertEquals(false, r.studyHall.registered);
        System.assertEquals(2, r.studyHall.attended);
        System.assertEquals(4, r.studyHall.held);
        System.assertEquals(false, r.studyHall.cameLast);
    }

    @IsTest
    static void nonYouthRecordReturnsNothing() {
        useSettings();
        Account mentor = person('Not', 'Youth', 'Mentor');
        YouthSummaryController.Summary r = YouthSummaryController.getSummary(mentor.Id);
        System.assertEquals(false, r.isYouth);
        System.assertEquals(null, r.mentor);
    }

    @IsTest
    static void restrictedFieldsAreNeverReturned() {
        useSettings();
        Account youth = person('Res', 'Test', 'Youth');
        update new Account(Id = youth.Id, Referral_Source__c = 'Juvenile court diversion',
            PersonBirthdate = Date.newInstance(2011, 4, 9));
        YouthSummaryController.Summary r = YouthSummaryController.getSummary(youth.Id);
        String json = JSON.serialize(r);
        System.assert(!json.containsIgnoreCase('diversion'), 'referral source leaked');
        System.assert(!json.contains('2011-04-09'), 'birthdate leaked');
    }
}