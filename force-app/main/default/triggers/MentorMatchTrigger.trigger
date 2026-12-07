trigger MentorMatchTrigger on Mentor_Match__c (before insert, before update) {
    MentorMatchService.validate(Trigger.new, Trigger.oldMap);
}