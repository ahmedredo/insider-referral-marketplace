package com.insider.referral.category;

import java.util.List;

import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.security.AuthPrincipal;

/** The signed-in person's own job categories (see {@link CategoryService}). */
@RestController
@RequestMapping("/api/v1/me/categories")
public class CategoryController {
    private final CategoryService categories;

    public CategoryController(CategoryService categories) { this.categories = categories; }

    public record Categories(List<String> categories) {}

    @GetMapping
    public Categories get(@AuthenticationPrincipal AuthPrincipal me) {
        return new Categories(categories.codes(me.id()));
    }

    @PutMapping
    public Categories put(@AuthenticationPrincipal AuthPrincipal me, @RequestBody Categories body) {
        return new Categories(categories.replace(me.id(), body == null ? null : body.categories()));
    }
}
