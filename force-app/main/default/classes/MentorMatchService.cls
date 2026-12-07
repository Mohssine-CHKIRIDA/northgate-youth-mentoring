/**
 * Match rule (SOW item 2). Called by MentorMatchTrigger.
 *
 * A match is refused, with a message for the staff member, when:
 *  - the mentor's background check status is not "Cleared"
 *  - the youth has no One-to-One Mentoring enrollment with status Active or Waiting
 *  - the same mentor and youth already have an active match
 *  - the mentor already has the maximum number of active matches (setting, default 2)
 *
 * Only matches that BECOME active (new, re-activated, or re-pointed to another
 * mentor or youth) are checked. Existing matches are never touched, so data that
 * already breaks the rule (for example three active matches for one mentor) is not
 * blocked from normal edits.
 *
 * "without sharing" on purpose: the rule must count EVERY active match, not only
 * the ones the current user can see. The class only reads, and it only adds errors.
 */
public without sharing class MentorMatchService {

    @TestVisible private static Boolean skip = false; // lets tests build over-limit data

    private static final String ACTIVE  = 'Active';
    private static final String CLEARED = 'Cleared';
    private static final String PROGRAM = 'One-to-One Mentoring';
    private static final Integer DEFAULT_LIMIT = 2;

    public static void validate(List<Mentor_Match__c> newList, Map<Id, Mentor_Match__c> oldMap) {
        if (skip) {
            return;
        }

        // 1. Which records need checking?
        List<Mentor_Match__c> candidates = new List<Mentor_Match__c>();
        Set<Id> mentorIds = new Set<Id>();
        Set<Id> youthIds = new Set<Id>();
        Set<Id> batchIds = new Set<Id>();
        for (Mentor_Match__c m : newList) {
            if (m.Status__c != ACTIVE || m.Mentor__c == null || m.Youth__c == null) {
                continue;
            }
            Mentor_Match__c old = (oldMap == null || m.Id == null) ? null : oldMap.get(m.Id);
            Boolean changed = old == null
                || old.Status__c != ACTIVE
                || old.Mentor__c != m.Mentor__c
                || old.Youth__c != m.Youth__c;
            if (!changed) {
                continue;
            }
            candidates.add(m);
            mentorIds.add(m.Mentor__c);
            youthIds.add(m.Youth__c);
            if (m.Id != null) {
                batchIds.add(m.Id);
            }
        }
        if (candidates.isEmpty()) {
            return;
        }

        // 2. Read what we need, once, with no queries inside the loop.
        Map<Id, Account> mentors = new Map<Id, Account>([
            SELECT Id, Background_Check_Status__c FROM Account WHERE Id IN :mentorIds
        ]);

        Set<Id> enrolledYouth = new Set<Id>();
        for (ProgramEnrollment pe : [
            SELECT AccountId FROM ProgramEnrollment
            WHERE AccountId IN :youthIds
              AND Program.Name = :PROGRAM
              AND Status IN ('Active', 'Waiting')
        ]) {
            enrolledYouth.add(pe.AccountId);
        }

        Map<Id, Integer> activeCount = new Map<Id, Integer>();
        Set<String> activePairs = new Set<String>();
        for (Mentor_Match__c existing : [
            SELECT Mentor__c, Youth__c FROM Mentor_Match__c
            WHERE Status__c = :ACTIVE AND Mentor__c IN :mentorIds AND Id NOT IN :batchIds
        ]) {
            Integer n = activeCount.containsKey(existing.Mentor__c) ? activeCount.get(existing.Mentor__c) : 0;
            activeCount.put(existing.Mentor__c, n + 1);
            activePairs.add(pairKey(existing.Mentor__c, existing.Youth__c));
        }

        Integer limitValue = DEFAULT_LIMIT;
        Northgate_Setting__mdt setting = Northgate_Setting__mdt.getInstance('Default');
        if (setting != null && setting.Match_Limit__c != null) {
            limitValue = Integer.valueOf(setting.Match_Limit__c);
        }

        // 3. Check each record in order. A record that passes counts toward the limit
        //    for the records after it in the same batch.
        for (Mentor_Match__c m : candidates) {
            List<String> problems = new List<String>();

            Account mentor = mentors.get(m.Mentor__c);
            if (mentor == null || mentor.Background_Check_Status__c != CLEARED) {
                problems.add('This mentor\'s background check is not cleared.');
            }
            if (!enrolledYouth.contains(m.Youth__c)) {
                problems.add('This youth is not enrolled in One-to-One Mentoring.');
            }

            String key = pairKey(m.Mentor__c, m.Youth__c);
            Integer current = activeCount.containsKey(m.Mentor__c) ? activeCount.get(m.Mentor__c) : 0;
            if (activePairs.contains(key)) {
                problems.add('This mentor is already matched with this youth.');
            } else if (current >= limitValue) {
                problems.add('This mentor already has ' + limitValue + ' active matches.');
            }

            if (problems.isEmpty()) {
                activeCount.put(m.Mentor__c, current + 1);
                activePairs.add(key);
            } else {
                m.addError(String.join(problems, ' '));
            }
        }
    }

    private static String pairKey(Id mentorId, Id youthId) {
        return String.valueOf(mentorId) + '|' + String.valueOf(youthId);
    }
}