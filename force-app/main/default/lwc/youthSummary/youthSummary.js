import { LightningElement, api, wire } from 'lwc';
import LOCALE from '@salesforce/i18n/locale';
import getSummary from '@salesforce/apex/YouthSummaryController.getSummary';

// Dates arrive as yyyy-mm-dd. Formatting here (not in the template) keeps each line
// one text string, so spacing and text direction stay correct in any locale.
function formatDate(value) {
    if (!value) {
        return '';
    }
    try {
        return new Intl.DateTimeFormat(LOCALE, {
            day: 'numeric',
            month: 'short',
            year: 'numeric',
            timeZone: 'UTC'
        }).format(new Date(`${value}T00:00:00Z`));
    } catch (e) {
        return value;
    }
}

export default class YouthSummary extends LightningElement {
    @api recordId;

    @wire(getSummary, { accountId: '$recordId' })
    summary;

    get data() {
        return this.summary && this.summary.data;
    }
    get isLoading() {
        return !this.summary || (!this.summary.data && !this.summary.error);
    }
    get hasError() {
        return !!(this.summary && this.summary.error);
    }
    get errorText() {
        const e = this.summary && this.summary.error;
        return (e && e.body && e.body.message) || 'The summary could not be loaded.';
    }
    get notYouth() {
        return this.data && !this.data.isYouth;
    }
    get isYouth() {
        return this.data && this.data.isYouth;
    }

    // Household and guardians
    get householdText() {
        return `Household: ${this.data.householdLabel || 'No household on file'}`;
    }
    get guardians() {
        return (this.data.guardians || []).map((g) => ({
            key: g.accountId,
            text: g.phone ? `${g.name} · ${g.phone}` : g.name
        }));
    }
    get hasGuardians() {
        return this.guardians.length > 0;
    }

    // Enrollments
    get enrollments() {
        return (this.data.enrollments || []).map((e, i) => {
            const waiting = e.status === 'Waiting';
            const date = formatDate(waiting ? e.waitingSince : e.startDate);
            const label = waiting ? 'Waiting since' : 'Start';
            const detail = date ? `${e.status} · ${label} ${date}` : e.status;
            return { key: `${e.programName}-${i}`, programName: e.programName, detail };
        });
    }
    get hasEnrollments() {
        return this.enrollments.length > 0;
    }

    // Mentor
    get mentor() {
        return this.data.mentor;
    }
    get hasMentor() {
        return !!this.data.mentor;
    }
    get matchedText() {
        const d = formatDate(this.mentor.matchStart);
        return d ? `Matched since ${d}` : '';
    }
    get daysText() {
        const m = this.mentor;
        if (!m || m.daysSince === null || m.daysSince === undefined) {
            return '';
        }
        return m.daysSince === 1 ? '1 day' : `${m.daysSince} days`;
    }
    get lastMeetingText() {
        const m = this.mentor;
        if (m.lastMeetingDate) {
            return `Last meeting: ${formatDate(m.lastMeetingDate)} (${this.daysText} ago)`;
        }
        return `No meetings logged. ${this.daysText} since the match started.`;
    }
    get flagText() {
        return `No meeting in ${this.daysText} (limit ${this.mentor.flagDays})`;
    }
    get meetings() {
        return (this.mentor.meetings || []).map((m, i) => ({
            key: `${m.meetingDate}-${i}`,
            text: `${formatDate(m.meetingDate)} · ${m.minutes} min`
        }));
    }
    get hasMeetings() {
        return this.meetings.length > 0;
    }

    // Study Hall
    get sh() {
        return this.data.studyHall;
    }
    get hasStudyHallData() {
        return this.sh.attended > 0;
    }
    get notRegisteredNote() {
        if (this.sh.registered || this.sh.attended === 0) {
            return '';
        }
        const n = this.sh.attended;
        return `Not registered, attended ${n} Saturday${n === 1 ? '' : 's'}`;
    }
    get cameLastText() {
        return `Came last Saturday: ${this.sh.cameLast ? 'Yes' : 'No'}`;
    }
    get attendanceText() {
        return `Attendance: ${this.sh.attended} of ${this.sh.held} Saturdays this term`;
    }
    get recentDates() {
        return (this.sh.recentDates || []).map((d) => ({ key: d, text: formatDate(d) }));
    }
}