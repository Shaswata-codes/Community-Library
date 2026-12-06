
import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";

console.log("Popular Books API started");

export default {
  fetch: withSupabase(
    { auth: ["publishable", "secret"] },
    async (req, ctx) => {
      try {
        // Allow only GET requests
        if (req.method !== "GET") {
          return Response.json(
            { error: "Method not allowed" },
            { status: 405 }
          );
        }

        // Fetch all borrowing records
        const { data: loans, error: loansError } =
          await ctx.supabaseAdmin
            .from("loans")
            .select("book_id");

        if (loansError) {
          throw loansError;
        }

        // Fetch book details
        const { data: books, error: booksError } =
          await ctx.supabaseAdmin
            .from("books")
            .select("id, title, author");

        if (booksError) {
          throw booksError;
        }

        // Count the number of times each book was borrowed
        const borrowCounts: Record<string, number> = {};

        for (const loan of loans ?? []) {
          borrowCounts[loan.book_id] =
            (borrowCounts[loan.book_id] || 0) + 1;
        }

        // Attach borrow counts to books
        const popularBooks = (books ?? []).map((book) => ({
          title: book.title,
          author: book.author,
          borrow_count: borrowCounts[book.id] || 0,
        }));

        // Sort by borrow count (highest first)
        popularBooks.sort(
          (a, b) =>
            b.borrow_count - a.borrow_count ||
            a.title.localeCompare(b.title)
        );

        // Return the top three books
        return Response.json({
          success: true,
          data: popularBooks.slice(0, 3),
        });

      } catch (error) {
        console.error("Popular books error:", error);

        return Response.json(
          {
            success: false,
            error: "Unable to fetch popular books",
          },
          { status: 500 }
        );
      }
    }
  ),
};
