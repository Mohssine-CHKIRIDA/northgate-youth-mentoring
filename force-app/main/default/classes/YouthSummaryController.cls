/**
 * Read-only data for the youthSummary component (SOW 3).
 * Runs in user mode, so field security applies.
 * Never queries birthdate, referral source, background check or meeting notes.
 */
public with sharing class YouthSummaryController {

    // The Study Hall program is identified by name. Documented assumption.
    private static final String STUDY_HALL = 'Saturday Study Hall';

    @TestVisible
    private static Northgate_Setting__mdt settingOverride;

    public class GuardianInfo {
        @AuraEnabled public Id accountId;
        @AuraEnabled public String name;
        @AuraEnabled public String phone;
    }
    public class EnrollmentInfo {
        @AuraEnabled public String programName;
        @AuraEnabled public String status;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date waitingSince;
    }
    public class MeetingInfo {
        @AuraEnabled public Date meetingDate;
        @AuraEnabled public Decimal minutes;
    }
    public class MentorInfo {
        @AuraEnabled public String mentorName;
        @AuraEnabled public Date matchStart;
        @AuraEnabled public Date lastMeetingDate;
        @AuraEnabled public Integer daysSince;
        @AuraEnabled public Boolean countedFromMatchStart = false;
        @AuraEnabled public Boolean flagged = false;
        @AuraEnabled public Integer flagDays;
        @AuraEnabled public List<MeetingInfo> meetings = new List<MeetingInfo>();
    }
    public class StudyHallInfo {
        @AuraEnabled public Boolean registered = false;
        @AuraEnabled public Integer attended = 0;
        @AuraEnabled public Integer held = 0;
        @AuraEnabled public Boolean cameLast = false;
        @AuraEnabled public Date lastSaturday;
        @AuraEnabled public List<Date> recentDates = new List<Date>();
    }
    public class Summary {
        @AuraEnabled public Boolean isYouth = false;
        @AuraEnabled public String youthName;
        @AuraEnabled public String householdLabel;
        @AuraEnabled public List<GuardianInfo> guardians = new List<GuardianInfo>();
        @AuraEnabled public List<EnrollmentInfo> enrollments = new List<EnrollmentInfo>();
        @AuraEnabled public MentorInfo mentor;
        @AuraEnabled public StudyHallInfo studyHall = new StudyHallInfo();
    }

    @AuraEnabled(cacheable=true)
    public static Summary getSummary(Id accountId) {
        Summary result = new Summary();

        Account acc = [
            SELECT Id, Name, PersonContactId, IsPersonAccount, Northgate_Role__c
            FROM Account WHERE Id = :accountId
            WITH USER_MODE LIMIT 1
        ];
        result.youthName = acc.Name;
        Boolean isYouth = acc.IsPersonAccount && acc.Northgate_Role__c != null
            && acc.Northgate_Role__c.contains('Youth');
        if (!isYouth) {
            return result;
        }
        result.isYouth = true;

        // Settings (no hard-coded numbers; fallbacks only if the record is missing)
        Northgate_Setting__mdt s = settingOverride != null
            ? settingOverride : Northgate_Setting__mdt.getInstance('Default');
        Integer flagDays = (s != null && s.Flag_Days__c != null) ? s.Flag_Days__c.intValue() : 21;
        Integer shown = (s != null && s.Meetings_Shown__c != null) ? s.Meetings_Shown__c.intValue() : 5;
        Date termStart = (s != null && s.Term_Start__c != null) ? s.Term_Start__c : Date.today().addDays(-120);
        Date termEnd = (s != null && s.Term_End__c != null) ? s.Term_End__c : Date.today().addDays(60);

        loadHousehold(acc, result);
        loadEnrollments(acc.Id, result);
        loadMentor(acc.Id, flagDays, shown, result);
        loadStudyHall(acc, termStart, termEnd, result);
        return result;
    }

    private static void loadHousehold(Account acc, Summary result) {
        Set<Id> householdIds = new Set<Id>();
        List<String> names = new List<String>();
        for (AccountContactRelation r : [
            SELECT AccountId, Account.Name
            FROM AccountContactRelation
            WHERE ContactId = :acc.PersonContactId
              AND Account.IsPersonAccount = false
              AND IsActive = true
            WITH USER_MODE ORDER BY CreatedDate
        ]) {
            householdIds.add(r.AccountId);
            names.add(r.Account.Name);
        }
        result.householdLabel = names.isEmpty() ? null : String.join(names, ', ');

        if (householdIds.isEmpty()) {
            return;
        }
        Set<Id> seen = new Set<Id>();
        for (AccountContactRelation g : [
            SELECT Contact.AccountId, Contact.Account.Name, Contact.Account.Phone
            FROM AccountContactRelation
            WHERE AccountId IN :householdIds
              AND IsActive = true
              AND Roles INCLUDES ('Guardian')
            WITH USER_MODE
        ]) {
            if (seen.add(g.Contact.AccountId)) {
                GuardianInfo gi = new GuardianInfo();
                gi.accountId = g.Contact.AccountId;
                gi.name = g.Contact.Account.Name;
                gi.phone = g.Contact.Account.Phone;
                result.guardians.add(gi);
            }
        }
    }

    private static void loadEnrollments(Id accountId, Summary result) {
        for (ProgramEnrollment pe : [
            SELECT Program.Name, Status, StartDate, ApplicationDate
            FROM ProgramEnrollment
            WHERE AccountId = :accountId
            WITH USER_MODE ORDER BY StartDate DESC NULLS LAST
        ]) {
            EnrollmentInfo e = new EnrollmentInfo();
            e.programName = pe.Program.Name;
            e.status = pe.Status;
            e.startDate = pe.StartDate;
            if (pe.Status == 'Waiting') {
                e.waitingSince = pe.StartDate != null ? pe.StartDate : pe.ApplicationDate;
            }
            result.enrollments.add(e);
            if (pe.Program.Name == STUDY_HALL && pe.Status == 'Active') {
    result.studyHall.registered = true;
}
        }
    }

    private static void loadMentor(Id youthId, Integer flagDays, Integer shown, Summary result) {
        List<Mentor_Match__c> matches = [
            SELECT Id, Mentor__r.Name, Start_Date__c
            FROM Mentor_Match__c
            WHERE Youth__c = :youthId AND Status__c = 'Active'
            WITH USER_MODE ORDER BY Start_Date__c DESC LIMIT 1
        ];
        if (matches.isEmpty()) {
            return;
        }
        Mentor_Match__c m = matches[0];
        MentorInfo mi = new MentorInfo();
        mi.mentorName = m.Mentor__r.Name;
        mi.matchStart = m.Start_Date__c;
        mi.flagDays = flagDays;

        Integer queryLimit = shown > 0 ? shown : 1;
        List<Mentoring_Meeting__c> meetings = [
            SELECT Meeting_Date__c, Duration_minutes__c
            FROM Mentoring_Meeting__c
            WHERE Mentor_Match__c = :m.Id
            WITH USER_MODE ORDER BY Meeting_Date__c DESC LIMIT :queryLimit
        ];
        for (Integer i = 0; i < meetings.size() && i < shown; i++) {
            MeetingInfo x = new MeetingInfo();
            x.meetingDate = meetings[i].Meeting_Date__c;
            x.minutes = meetings[i].Duration_minutes__c;
            mi.meetings.add(x);
        }
        if (!meetings.isEmpty()) {
            mi.lastMeetingDate = meetings[0].Meeting_Date__c;
            mi.daysSince = mi.lastMeetingDate.daysBetween(Date.today());
        } else if (mi.matchStart != null) {
            mi.countedFromMatchStart = true;
            mi.daysSince = mi.matchStart.daysBetween(Date.today());
        }
        mi.flagged = mi.daysSince != null && mi.daysSince > flagDays;
        result.mentor = mi;
    }

    private static void loadStudyHall(Account acc, Date termStart, Date termEnd, Summary result) {
        Datetime termStartDt = Datetime.newInstance(termStart, Time.newInstance(0, 0, 0, 0));
        Datetime termEndDt = Datetime.newInstance(termEnd.addDays(1), Time.newInstance(0, 0, 0, 0));
        Datetime nowDt = Datetime.now();
        Datetime upper = nowDt < termEndDt ? nowDt : termEndDt;

        // Saturdays held = Study Hall sessions this term that have already started.
        List<BenefitSession> held = [
            SELECT Id, StartDateTime
            FROM BenefitSession
            WHERE BenefitSchedule.Benefit.Program.Name = :STUDY_HALL
              AND StartDateTime >= :termStartDt AND StartDateTime <= :upper
            WITH USER_MODE ORDER BY StartDateTime DESC
        ];
        StudyHallInfo sh = result.studyHall;
        sh.held = held.size();
        if (held.isEmpty()) {
            return;
        }
        sh.lastSaturday = held[0].StartDateTime.date();

        Set<Id> heldIds = new Set<Id>();
        for (BenefitSession bs : held) {
            heldIds.add(bs.Id);
        }
        List<Id> recipientIds = new List<Id>{ acc.Id };
        if (acc.PersonContactId != null) {
            recipientIds.add(acc.PersonContactId);
        }
        Set<Id> attendedSessions = new Set<Id>();
        for (BenefitDisbursement d : [
            SELECT BenefitSessionId
            FROM BenefitDisbursement
            WHERE DisbursementStatus = 'Completed'
              AND BenefitSessionId IN :heldIds
              AND (RecipientId IN :recipientIds OR ProgramEnrollment.AccountId = :acc.Id)
            WITH USER_MODE
        ]) {
            attendedSessions.add(d.BenefitSessionId);
        }
        sh.attended = attendedSessions.size();
        sh.cameLast = attendedSessions.contains(held[0].Id);
        for (BenefitSession bs : held) {
            if (attendedSessions.contains(bs.Id) && sh.recentDates.size() < 5) {
                sh.recentDates.add(bs.StartDateTime.date());
            }
        }
    }
}