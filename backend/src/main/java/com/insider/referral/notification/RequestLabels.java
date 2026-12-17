package com.insider.referral.notification;

import java.util.Collection;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;
import java.util.stream.Collectors;

import org.springframework.stereotype.Component;

import com.insider.referral.company.Company;
import com.insider.referral.company.CompanyRepository;
import com.insider.referral.opportunity.Opportunity;
import com.insider.referral.opportunity.OpportunityRepository;
import com.insider.referral.request.ReferralRequest;
import com.insider.referral.request.ReferralRequestRepository;

/**
 * The job and company a request is about, so an alert can say "Backend Engineer at Vodafone" instead of only
 * "request #5". Added to new alerts when they are sent, and to older saved ones when the list is read.
 */
@Component
public class RequestLabels {
    static final String TITLE = "opportunityTitle", COMPANY = "company";

    private final ReferralRequestRepository requests;
    private final OpportunityRepository opportunities;
    private final CompanyRepository companies;

    public RequestLabels(ReferralRequestRepository requests, OpportunityRepository opportunities, CompanyRepository companies) {
        this.requests = requests;
        this.opportunities = opportunities;
        this.companies = companies;
    }

    /** Request id → {opportunityTitle, company}; requests that no longer exist are left out. */
    public Map<Long, Map<String, String>> of(Collection<Long> requestIds) {
        if (requestIds.isEmpty()) return Map.of();
        List<ReferralRequest> rs = requests.findAllById(requestIds);
        Map<Long, Opportunity> opps = opportunities.findAllById(rs.stream().map(ReferralRequest::getOpportunityId).distinct().toList())
                .stream().collect(Collectors.toMap(Opportunity::getId, Function.identity()));
        Map<Long, String> names = companies.findAllById(opps.values().stream().map(Opportunity::getCompanyId).distinct().toList())
                .stream().collect(Collectors.toMap(Company::getId, Company::getName));
        Map<Long, Map<String, String>> out = new HashMap<>();
        for (ReferralRequest r : rs) {
            Opportunity o = opps.get(r.getOpportunityId());
            if (o == null) continue;
            Map<String, String> m = new HashMap<>();
            m.put(TITLE, o.getTitle());
            String company = names.get(o.getCompanyId());
            if (company != null) m.put(COMPANY, company);
            out.put(r.getId(), m);
        }
        return out;
    }

    /** The request id in an alert's payload, or null. */
    static Long requestId(Map<String, ?> payload) {
        Object id = payload == null ? null : payload.get("requestId");
        if (id instanceof Number n) return n.longValue();
        if (id instanceof String s) {
            try {
                return Long.valueOf(s);
            } catch (NumberFormatException e) {
                return null;
            }
        }
        return null;
    }

    /** The payload with the job and company added (a copy), or the same payload when there is nothing to add. */
    public Map<String, Object> addTo(Map<String, Object> payload) {
        Long id = requestId(payload);
        if (id == null || (payload.get(TITLE) != null && payload.get(COMPANY) != null)) return payload;
        Map<String, String> found = of(List.of(id)).get(id);
        if (found == null) return payload;
        Map<String, Object> p = new HashMap<>(payload);
        found.forEach(p::putIfAbsent);
        return p;
    }
}
